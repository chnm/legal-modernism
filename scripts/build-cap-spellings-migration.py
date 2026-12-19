#!/usr/bin/env python3
r"""Build the migration that reads the CAP opinions' reporter spellings (issue #522).

Two probes of the CAP ledger's own citations say what a spelling is:

  * TestWhitelistProbe (go/linker/whitelist_probe_test.go) over the spellings
    the linker skips, as for the treatises (issue #407), and
  * TestStateReadingProbe (go/linker/state_reading_probe_test.go) over the
    listed spellings that mostly miss in the opinions of one state, read as
    each reporter of that state.

This script takes what the probes propose, and the readings given by hand in
db/whitelist-hand-readings-cap.tsv, and writes

  * the migration: rows for legalhist.whitelist, the readings that hold in one
    state for legalhist.whitelist_state_readings, and the few corrections to
    other tables that the probes pointed to, and
  * db/whitelist-candidates-cap.tsv, every decision with its evidence.

A skipped spelling is seeded when the probe proposes a reporter for it
(sections PROPOSED, PROPOSED_UNNAMED and STUBONLY), unless the hand file says
to skip it. A spelling the whitelist calls junk is changed on the same
evidence. A state reading is seeded when the state probe proposes one, unless
the hand file makes the reading for every state instead. The migration's down
puts back what WHITELIST.tsv says was there.

WHITELIST.tsv is the whitelist the migration will be applied to, and
REPORTERS.tsv the reporters:

  \copy (SELECT reporter_found, COALESCE(reporter_standard, ''), junk, COALESCE(junk_kind, ''), COALESCE(fallback_standard, '') FROM legalhist.whitelist) TO 'whitelist.tsv'
  \copy (SELECT reporter_standard FROM legalhist.reporters) TO 'reporters.tsv'

Usage: build-cap-spellings-migration.py PROBE.tsv STATE.tsv HAND.tsv WHITELIST.tsv REPORTERS.tsv OUT.sql CANDIDATES.tsv
"""
import ast
import sys

PROBE, STATE, HAND, WHITELIST, REPORTERS, OUT_SQL, OUT_TSV = sys.argv[1:8]

SEEDED = ("PROPOSED", "PROPOSED_UNNAMED", "STUBONLY")


def unquote(s):
    """A field the Go tests wrote with %q."""
    return ast.literal_eval(s) if s.startswith('"') else s


def copy_unescape(s):
    """A field of psql's \\copy text format."""
    out, i = [], 0
    while i < len(s):
        if s[i] == "\\" and i + 1 < len(s):
            out.append({"t": "\t", "n": "\n", "\\": "\\"}.get(s[i + 1], s[i + 1]))
            i += 2
        else:
            out.append(s[i])
            i += 1
    return "".join(out)


def q(s):
    return "'" + s.replace("'", "''") + "'"


def rows(path):
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.startswith("#") or not line.strip():
                continue
            yield line.rstrip("\n").split("\t")


def source_line(path):
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.startswith("# source:"):
                return line[len("# source:"):].strip()
    return ""


whitelist = {}
for p in rows(WHITELIST):
    p = [copy_unescape(x) for x in p]
    whitelist[p[0]] = {"std": p[1], "junk": p[2] == "t", "kind": p[3], "fallback": p[4]}
reporters = {copy_unescape(p[0]) for p in rows(REPORTERS)}

hand_reporter, hand_state, skip, nostate = {}, [], {}, {}
for p in rows(HAND):
    p += [""] * (6 - len(p))
    kind, found, state, std, fallback, note = p[:6]
    if kind == "reporter":
        hand_reporter[found] = (std, fallback, note)
    elif kind == "state":
        hand_state.append((found, state, std, note))
    elif kind == "skip":
        skip[found] = note
    elif kind == "nostate":
        nostate[(found, state)] = note
    else:
        sys.exit("%s: unknown kind %r" % (HAND, kind))

for found, (std, fallback, _) in hand_reporter.items():
    for r in (std, fallback):
        if r and r not in reporters:
            sys.exit("hand reading of %r: no reporter %r" % (found, r))

# --- the skipped spellings ---------------------------------------------------

inserts = []   # (found, std, fallback)
unjunk = []    # (found, std, old kind)
changes = []   # (found, std, fallback, old std, old fallback)
decisions = [] # (decision, count, found, state, was, reading, evidence, example)

for p in rows(PROBE):
    section, count, status, found, std = p[0], int(p[1]), p[2], unquote(p[3]), unquote(p[4])
    if section not in SEEDED:
        continue
    evidence = "%s: of %s sampled %s linked, name agrees %s, differs %s, first pages %s against %s by chance, stubs %s" % (
        section.lower(), p[6], p[7], p[8], p[9], p[15], p[16], p[10])
    example = unquote(p[14])
    w = whitelist.get(found)
    was = "unlisted" if w is None else ("junk" if w["junk"] else w["std"])
    if found in hand_reporter:
        continue  # decided by hand, below
    if found in skip:
        decisions.append(("skipped", count, found, "", was, std, skip[found] + "; " + evidence, example))
        continue
    if w is not None and not w["junk"]:
        continue  # listed since the sample was drawn
    if std not in reporters:
        sys.exit("probe reading of %r: no reporter %r" % (found, std))
    if found in reporters and found != std:
        # A standard spelling belongs to its own reporter (issue #289).
        decisions.append(("skipped", count, found, "", was, std, "the spelling is the standard one of another reporter; " + evidence, example))
        continue
    if w is None:
        inserts.append((found, std, ""))
    else:
        unjunk.append((found, std, w["kind"]))
    decisions.append(("reporter", count, found, "", was, std, evidence, example))

for found, (std, fallback, note) in sorted(hand_reporter.items()):
    w = whitelist.get(found)
    reading = std + (" (then " + fallback + ")" if fallback else "")
    if w is None:
        inserts.append((found, std, fallback))
        decisions.append(("reporter", 0, found, "", "unlisted", reading, "by hand: " + note, ""))
    elif w["junk"]:
        sys.exit("hand reading of %r: the whitelist calls it junk; not handled" % found)
    else:
        changes.append((found, std, fallback, w["std"], w["fallback"]))
        decisions.append(("reporter", 0, found, "", w["std"], reading, "by hand: " + note, ""))

# --- the state readings ------------------------------------------------------

states = []  # (found, state, std)
for p in rows(STATE):
    section, count, found, state = p[0], int(p[1]), unquote(p[2]), p[3]
    own, std = unquote(p[4]), unquote(p[8])
    if section != "PROPOSED":
        continue
    evidence = "of %s sampled %s linked, name agrees %s, differs %s, first pages %s against %s by chance; as %s name agrees %s, differs %s" % (
        p[9], p[10], p[11], p[12], p[14], p[15], own, p[5], p[6])
    example = unquote(p[18])
    if (found, state) in nostate:
        decisions.append(("skipped", count, found, state, own, std, nostate[(found, state)] + "; " + evidence, example))
        continue
    if found not in whitelist or whitelist[found]["junk"]:
        sys.exit("state reading of %r: not a listed spelling" % found)
    states.append((found, state, std))
    decisions.append(("state", count, found, state, own, std, evidence, example))
for found, state, std, note in hand_state:
    if std not in reporters:
        sys.exit("hand state reading of %r: no reporter %r" % (found, std))
    if found not in whitelist or whitelist[found]["junk"]:
        sys.exit("hand state reading of %r: not a listed spelling" % found)
    states.append((found, state, std))
    decisions.append(("state", 0, found, state, whitelist[found]["std"], std, "by hand: " + note, ""))

inserts.sort()
unjunk.sort()
changes.sort()
states.sort()


def values(tuples, indent="  "):
    return ",\n".join(indent + "(" + ", ".join("NULL" if x is None else q(x) for x in t) + ")" for t in tuples)


up = []
up.append("""-- migrate:up
SET ROLE = law_admin;

-- Read the reporter spellings of the CAP opinions (issue #522).
--
-- The whitelist was built from the treatises. The opinions spell the same
-- reporters in ways the treatises do not, and three things follow from asking
-- the opinions' own citations what each spelling is, as issue #407 asked the
-- treatises'.
--
-- 1. Spellings the linker skipped. TestWhitelistProbe read a sample of each
--    skipped spelling with twenty citations or more as every reporter it is
--    near, and proposed the one whose cases begin on the cited pages under the
--    printed names. %(n_insert)d spellings are added and %(n_unjunk)d that the whitelist
--    called junk are made reporters.
--
-- 2. Spellings read as the wrong reporter. "St. Rep." was the New York
--    Reports and is the New York State Reporter; "B. M." was Burrow and is
--    Ben Monroe; "ch." was the Chancery Division and is a chapter of a
--    statute. %(n_change)d rows are changed by hand, each for the reason given in
--    db/whitelist-hand-readings-cap.tsv.
--
-- 3. Spellings that mean another reporter in one state. A court cites its own
--    state's reports by the shortest name that will do: "How." is Howard's
--    United States Reports, but in a New York opinion Howard's Practice
--    Reports and in a Mississippi one Howard's Mississippi Reports. One
--    fallback_standard cannot hold both, so the readings go in a table of
--    their own, legalhist.whitelist_state_readings: in the opinions of this
--    jurisdiction the spelling is this reporter. TestStateReadingProbe read
--    the misses of every listed spelling, in every state where most of its
--    citations miss, as each reporter of that state. %(n_state)d readings are seeded.
--    The linker tries the state's reporter first and, when it finds no case,
--    reads the citation as it did before. The treatises have no citing state
--    and are read as before.
--
-- Written by scripts/build-cap-spellings-migration.py; every decision and its
-- evidence is in db/whitelist-candidates-cap.tsv.
-- Probe of the skipped spellings: %(probe_source)s
-- Probe of the state readings:    %(state_source)s

CREATE TABLE IF NOT EXISTS legalhist.whitelist_state_readings (
  reporter_found    text NOT NULL,
  jurisdiction      text NOT NULL,
  reporter_standard text NOT NULL,
  CONSTRAINT whitelist_state_readings_pkey PRIMARY KEY (reporter_found, jurisdiction),
  CONSTRAINT fk_whitelist_state_readings_found FOREIGN KEY (reporter_found)
    REFERENCES legalhist.whitelist (reporter_found) ON UPDATE CASCADE ON DELETE CASCADE,
  CONSTRAINT fk_whitelist_state_readings_standard FOREIGN KEY (reporter_standard)
    REFERENCES legalhist.reporters (reporter_standard) ON UPDATE CASCADE,
  CONSTRAINT chk_whitelist_state_readings_jurisdiction CHECK (jurisdiction ~ '^[a-z]+:[a-z]+$')
);

COMMENT ON TABLE legalhist.whitelist_state_readings IS
  'What a reporter spelling means in the opinions of one jurisdiction, where that is another reporter than legalhist.whitelist gives it: "How." is How. Pr. in us:ny and Howard in us:ms (issue #522). The linker tries this reading first for a citation whose citing document is of the jurisdiction, and the whitelist''s when it finds no case.';
COMMENT ON COLUMN legalhist.whitelist_state_readings.jurisdiction IS
  'The citing document''s jurisdiction, a code of legalhist.cap_jurisdiction_codes.jurisdiction (us:ny).';
""")

up.append("""-- 1. The skipped spellings the probe read.
INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk, fallback_standard)
SELECT v.reporter_found, v.reporter_standard, false, NULLIF(v.fallback_standard, '')
FROM (VALUES
%s
) AS v (reporter_found, reporter_standard, fallback_standard)
WHERE NOT EXISTS (
  SELECT 1 FROM legalhist.reporters r
  WHERE r.reporter_standard = v.reporter_found AND r.reporter_standard <> v.reporter_standard
)
ON CONFLICT (reporter_found) DO NOTHING;
""" % values(inserts))

up.append("""-- The spellings the whitelist called junk that the probe shows are reporters.
UPDATE legalhist.whitelist AS w
SET junk = false, reporter_standard = v.reporter_standard, junk_kind = NULL
FROM (VALUES
%s
) AS v (reporter_found, reporter_standard)
WHERE w.reporter_found = v.reporter_found AND w.junk;
""" % values([(f, s) for f, s, _ in unjunk]))

up.append("""-- 2. The spellings read as the wrong reporter, changed by hand.
UPDATE legalhist.whitelist AS w
SET reporter_standard = v.reporter_standard, fallback_standard = NULLIF(v.fallback_standard, '')
FROM (VALUES
%s
) AS v (reporter_found, reporter_standard, fallback_standard, was_standard)
WHERE w.reporter_found = v.reporter_found AND w.reporter_standard = v.was_standard AND NOT w.junk;
""" % values([(f, s, fb, old) for f, s, fb, old, _ in changes]))

up.append("""-- The Texas Court of Appeals Reports (volumes 1-30, 1876-1892) and the Texas
-- Criminal Reports (volume 31 on) are one numbered series, and the opinions
-- cite either under the other's name: "7 Texas Crim. App. 5" is 7 Tex. Ct.
-- App. 5, and "44 Tex. App. 100" is 44 Tex. Crim. 100. Neither holds a volume
-- of the other's numbers, so each spelling of one falls back to the other
-- when its volume is absent.
UPDATE legalhist.whitelist
SET fallback_standard = 'Tex. Ct. App.'
WHERE reporter_standard = 'Tex. Crim.' AND fallback_standard IS NULL AND NOT junk;
UPDATE legalhist.whitelist
SET fallback_standard = 'Tex. Crim.'
WHERE reporter_standard = 'Tex. Ct. App.' AND fallback_standard IS NULL AND NOT junk;

-- CAP cites both series of Abbott's Practice Reports as "Abb. Pr.": its
-- reporter "Abb. Pr. (n.s.)" holds 1,075 cases and no cite of that spelling.
-- None of the 1,347 citations of the new series linked. Where a page begins a
-- case in each series the linker's rule for a shared cite decides: the
-- printed name, or the longer case.
UPDATE legalhist.reporters
SET reporter_cap = 'Abb. Pr.'
WHERE reporter_standard = 'Abb. Pr. (n.s.)' AND reporter_cap IS NULL;
""")

up.append("""-- 3. What a spelling means in the opinions of one state.
INSERT INTO legalhist.whitelist_state_readings (reporter_found, jurisdiction, reporter_standard)
SELECT v.reporter_found, v.jurisdiction, v.reporter_standard
FROM (VALUES
%s
) AS v (reporter_found, jurisdiction, reporter_standard)
WHERE EXISTS (SELECT 1 FROM legalhist.whitelist w WHERE w.reporter_found = v.reporter_found AND NOT w.junk)
ON CONFLICT (reporter_found, jurisdiction) DO NOTHING;
""" % values(states))

down = []
down.append("""-- migrate:down
SET ROLE = law_admin;

DROP TABLE IF EXISTS legalhist.whitelist_state_readings;

UPDATE legalhist.reporters
SET reporter_cap = NULL
WHERE reporter_standard = 'Abb. Pr. (n.s.)' AND reporter_cap = 'Abb. Pr.';

-- No spelling of either Texas series had a fallback before.
UPDATE legalhist.whitelist
SET fallback_standard = NULL
WHERE (reporter_standard = 'Tex. Crim.' AND fallback_standard = 'Tex. Ct. App.')
   OR (reporter_standard = 'Tex. Ct. App.' AND fallback_standard = 'Tex. Crim.');
""")

down.append("""UPDATE legalhist.whitelist AS w
SET reporter_standard = v.was_standard, fallback_standard = NULLIF(v.was_fallback, '')
FROM (VALUES
%s
) AS v (reporter_found, reporter_standard, was_standard, was_fallback)
WHERE w.reporter_found = v.reporter_found AND w.reporter_standard = v.reporter_standard AND NOT w.junk;
""" % values([(f, s, old, oldfb) for f, s, _, old, oldfb in changes]))

down.append("""UPDATE legalhist.whitelist AS w
SET junk = true, reporter_standard = NULL, fallback_standard = NULL, fallback_any_miss = false,
    junk_kind = NULLIF(v.was_kind, '')
FROM (VALUES
%s
) AS v (reporter_found, reporter_standard, was_kind)
WHERE w.reporter_found = v.reporter_found AND w.reporter_standard = v.reporter_standard AND NOT w.junk;
""" % values(unjunk))

down.append("""DELETE FROM legalhist.whitelist AS w
USING (VALUES
%s
) AS v (reporter_found, reporter_standard)
WHERE w.reporter_found = v.reporter_found AND w.reporter_standard = v.reporter_standard AND NOT w.junk;
""" % values([(f, s) for f, s, _ in inserts]))

params = {
    "n_insert": len(inserts), "n_unjunk": len(unjunk), "n_change": len(changes), "n_state": len(states),
    "probe_source": source_line(PROBE), "state_source": source_line(STATE),
}
with open(OUT_SQL, "w", encoding="utf-8") as f:
    f.write(up[0] % params)
    f.write("\n" + "\n".join(up[1:]))
    f.write("\n" + "\n".join(down))

with open(OUT_TSV, "w", encoding="utf-8") as f:
    f.write("""# Reporter spellings of the CAP opinions, and what was made of them (issue #522).
# Written by scripts/build-cap-spellings-migration.py from the files TestWhitelistProbe and
# TestStateReadingProbe wrote and db/whitelist-hand-readings-cap.tsv.
# source, skipped spellings: %(probe_source)s
# source, state readings: %(state_source)s
#
# decision: reporter, a whitelist row added or changed; state, a row of
# legalhist.whitelist_state_readings; skipped, proposed by a probe and not seeded.
# citations: the spelling's citations in the ledger, or for a state reading its misses in
# that state; 0 for a reading given by hand.
# was: unlisted, junk, or the reporter the whitelist read the spelling as.
decision\tcitations\treporter_found\tjurisdiction\twas\treading\tevidence\texample
""" % params)
    order = {"reporter": 0, "state": 1, "skipped": 2}
    for d in sorted(decisions, key=lambda d: (order[d[0]], -d[1], d[2], d[3])):
        f.write("\t".join(str(x).replace("\t", " ").replace("\n", " ") for x in d) + "\n")

print("whitelist rows added %d, junk made reporters %d, changed by hand %d, state readings %d, skipped %d" % (
    len(inserts), len(unjunk), len(changes), len(states), sum(1 for d in decisions if d[0] == "skipped")))
