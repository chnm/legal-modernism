package linker

import (
	"bufio"
	"context"
	"fmt"
	"math"
	"os"
	"sort"
	"strconv"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/lmullen/legal-modernism/go/citations"
	"github.com/stretchr/testify/require"
)

// TestWhitelistProbe reads the reporter spellings the linker skips from the
// evidence of their own citations (issue #407).
//
// Earlier rounds proposed a whitelist row when a spelling was one OCR
// confusion away from a listed one, and had to set most of them aside: "Out."
// is one letter from "Ont.", and is also Outerbridge's reports. This asks the
// citations. For each skipped spelling it takes every reporter whose listed
// spellings or title it resembles, links a sample of the spelling's own
// citations as that reporter, and counts what happens. A spelling that is the
// reporter lands on the first pages of cases, and the case names printed with
// the citations are the names of the cases found. A spelling that is not lands
// on first pages no more often than the same cites seven pages on, and the
// names do not agree.
//
// It writes one line for each spelling: the reporter that did best, how it
// did, the runner-up, and a section, which is what the evidence amounts to
// (judgeProbe). scripts/build-whitelist-probe-migration.py turns that file
// into a seed migration.
//
// The inputs are files, because the queries that draw them are slow; both are
// in db/queries/whitelist-probe-sample.sql.
//
//	LAW_PROBE_CITES     the sample: up to 40 citations of each skipped spelling
//	LAW_PROBE_BASELINE  how each reporter's listed spellings link now
//	LAW_PROBE_HAND      readings given by hand, to be probed too (optional;
//	                    db/whitelist-hand-readings.tsv)
//	LAW_PROBE_SOURCE    a line saying where the sample came from, copied to
//	                    the output (optional)
//	LAW_PROBE_DSN       the database the linker's tables are loaded from;
//	                    LAW_CLAUDE if unset
//	LAW_SUGGEST_OUT     the file to write
//
//	LAW_MEASURE=1 LAW_PROBE_CITES=cites.tsv LAW_PROBE_BASELINE=baseline.tsv \
//	  LAW_PROBE_HAND=db/whitelist-hand-readings.tsv LAW_SUGGEST_OUT=probe.tsv \
//	  go test ./go/linker/ -run WhitelistProbe -v -timeout 60m
//
// It holds the linker's tables in memory, about 6 GB, and takes five minutes
// for 58,000 spellings.
func TestWhitelistProbe(t *testing.T) {
	if os.Getenv("LAW_MEASURE") == "" {
		t.Skip("LAW_MEASURE not set; skipping suggestion generator")
	}
	dsn := os.Getenv("LAW_PROBE_DSN")
	if dsn == "" {
		dsn = os.Getenv("LAW_CLAUDE")
	}
	require.NotEmpty(t, dsn, "LAW_MEASURE is set but neither LAW_PROBE_DSN nor LAW_CLAUDE is")
	citesPath := os.Getenv("LAW_PROBE_CITES")
	require.NotEmpty(t, citesPath, "LAW_PROBE_CITES must name the sample of citations")
	outPath := os.Getenv("LAW_SUGGEST_OUT")
	require.NotEmpty(t, outPath, "LAW_SUGGEST_OUT must name the file to write")

	ctx := context.Background()
	pool, err := pgxpool.New(ctx, dsn)
	require.NoError(t, err)
	defer pool.Close()
	tables, err := Load(ctx, citations.NewLinkerDBStore(pool))
	require.NoError(t, err)

	// The reporters' titles, for a spelling that is a reporter's name written
	// out ("Carrington & Payne") or abbreviated some unlisted way ("B. &
	// Cressw."), which is near no listed spelling.
	titles := make(map[string][]string)
	// A reporter with no listed spelling at all has no whitelist entry to
	// probe with, so one is made from its row.
	fromRow := make(map[string]*citations.WhitelistEntry)
	rows, err := pool.Query(ctx, `
		SELECT reporter_standard, reporter_title, reporter_cap, COALESCE(jurisdiction, ''), COALESCE(single_vol, false),
		       COALESCE(cited_by_year_from, 0), COALESCE(paged_volumes, 0)
		FROM legalhist.reporters WHERE reporter_title IS NOT NULL AND COALESCE(type, '') <> 'statute'`)
	require.NoError(t, err)
	for rows.Next() {
		var std, title string
		e := &citations.WhitelistEntry{}
		require.NoError(t, rows.Scan(&std, &title, &e.ReporterCAP, &e.Jurisdiction, &e.SingleVol, &e.CitedByYearFrom, &e.PagedVolumes))
		titles[std] = titleWords(title)
		name := std
		e.ReporterStandard = &name
		e.UK = strings.HasPrefix(e.Jurisdiction, "uk")
		_, e.CAPDifferent = tables.diffvols[std]
		fromRow[std] = e
	}
	require.NoError(t, rows.Err())
	rows.Close()
	titled := make([]string, 0, len(titles))
	for std := range titles {
		titled = append(titled, std)
	}
	sort.Strings(titled)

	baseline := readBaseline(t, os.Getenv("LAW_PROBE_BASELINE"))
	hand := readHandReadings(t, os.Getenv("LAW_PROBE_HAND"), tables)
	spellings := readProbeCites(t, citesPath)

	// Every listed spelling by canonical form, with the readings it has.
	type listed struct {
		key      string
		folded   string
		readings map[string]bool // reporter_standard, or "JUNK" / "STATUTE"
	}
	byKey := make(map[string]*listed)
	rep := make(map[string]*citations.WhitelistEntry) // a representative entry for each reporter
	found := make([]string, 0, len(tables.whitelist))
	for f := range tables.whitelist {
		found = append(found, f)
	}
	sort.Strings(found)
	for _, f := range found {
		e := tables.whitelist[f]
		key := canonSpelling(f)
		if letters(key) < 2 {
			continue
		}
		l := byKey[key]
		if l == nil {
			l = &listed{key: key, folded: foldSpelling(key), readings: make(map[string]bool)}
			byKey[key] = l
		}
		switch {
		case e.Junk:
			l.readings["JUNK"] = true
		case e.Statute:
			l.readings["STATUTE"] = true
		default:
			std := *e.ReporterStandard
			l.readings[std] = true
			// Prefer the row that is the reporter's own standard spelling.
			if cur, ok := rep[std]; !ok || (f == std && cur != nil) {
				plain := *e
				plain.Fallback = nil
				plain.FallbackAnyMiss = false
				rep[std] = &plain
			}
		}
	}
	// A listed spelling is also near in its short form, so that "Co." finds
	// the reporter of "Co. Rep."; and a reporter's own standard spelling is a
	// spelling of it whether or not the whitelist lists it.
	for _, f := range found {
		e := tables.whitelist[f]
		if e.Junk || e.Statute {
			continue
		}
		base := strings.TrimSpace(reTrailingReports.ReplaceAllString(f, ""))
		if base == f {
			continue
		}
		key := canonSpelling(base)
		if letters(key) < 2 {
			continue
		}
		l := byKey[key]
		if l == nil {
			l = &listed{key: key, folded: foldSpelling(key), readings: make(map[string]bool)}
			byKey[key] = l
		}
		l.readings[*e.ReporterStandard] = true
	}
	for std := range fromRow {
		key := canonSpelling(std)
		if letters(key) < 2 {
			continue
		}
		l := byKey[key]
		if l == nil {
			l = &listed{key: key, folded: foldSpelling(key), readings: make(map[string]bool)}
			byKey[key] = l
		}
		l.readings[std] = true
	}
	keys := make([]*listed, 0, len(byKey))
	for _, l := range byKey {
		keys = append(keys, l)
	}
	sort.Slice(keys, func(i, j int) bool { return keys[i].key < keys[j].key })

	type verdict struct {
		section string
		sp      *probeSpelling
		best    probeTally
		second  probeTally
		near    string // nearest listed reading when nothing is proposed
	}
	var out []verdict

	names := sortedSpellings(spellings)
	for _, name := range names {
		sp := spellings[name]
		if sp.status == citations.StatusSkippedNotWhitelisted {
			if _, ok := tables.spellings.resolve(name); ok {
				continue // read by normalization already (issue #481)
			}
		}
		if letters(canonSpelling(name)) < 2 {
			out = append(out, verdict{section: "NOREADING", sp: sp})
			continue
		}
		// The spelling is tried as it stands and without a parenthetical or
		// a trailing "Rep.": "Johns. Ch. (N. Y.)" is near nothing, and
		// "Johns. Ch." is listed.
		forms := []string{name}
		if base := strings.TrimSpace(reTrailingReports.ReplaceAllString(reParenthetical.ReplaceAllString(name, " "), "")); base != name && letters(base) >= 2 {
			forms = append(forms, base)
		}

		cands := make(map[string]string) // reporter_standard -> how it is near
		nearJunk := ""
		for _, form := range forms {
			key := canonSpelling(form)
			folded := foldSpelling(key)
			// The reporters whose listed spellings are near this one.
			for _, l := range keys {
				how := nearSpelling(key, folded, l.key, l.folded)
				if key == l.key {
					how = "case"
				}
				if how == "" {
					continue
				}
				for r := range l.readings {
					if r == "JUNK" || r == "STATUTE" {
						if nearJunk == "" || how == "fold" {
							nearJunk = r + ":" + l.key
						}
						continue
					}
					if prev, ok := cands[r]; !ok || rankHow(how) < rankHow(prev) {
						cands[r] = how
					}
				}
			}
			// And the reporters whose titles the spelling abbreviates.
			if words := spellingWords(form); len(words) > 0 {
				for _, std := range titled {
					if _, ok := cands[std]; ok {
						continue
					}
					if abbreviates(words, titles[std]) {
						cands[std] = "title"
					}
				}
			}
		}
		// A reading given by hand is probed like any other, so that the
		// evidence for it, or against it, is in the file.
		if std, ok := hand[name]; ok {
			cands[std] = "hand"
		}
		if len(cands) == 0 {
			out = append(out, verdict{section: "NOREADING", sp: sp, near: nearJunk})
			continue
		}

		var tallies []probeTally
		for std, how := range cands {
			entry := rep[std]
			if entry == nil {
				entry = fromRow[std]
			}
			if entry == nil {
				continue
			}
			tl := probeTally{std: std, how: how}
			for i := range sp.cites {
				// The chance control: the same cites with no name, at the
				// page printed and seven pages on. A spelling that is the
				// reporter lands on the first pages of cases; anything else
				// with numbers round it (a treatise, a statute, a date) lands
				// on them no more often seven pages on than where it points.
				plain := sp.cites[i]
				plain.CaseName, plain.CaseNameSource = "", ""
				if probeHit(route(&plain, entry, tables, &citations.LinkResult{CitationID: plain.ID})) {
					tl.hit++
				}
				moved := sp.cites[i]
				moved.CaseName, moved.CaseNameSource = "", ""
				moved.Page += 7
				if probeHit(route(&moved, entry, tables, &citations.LinkResult{CitationID: moved.ID})) {
					tl.chance++
				}

				c := sp.cites[i] // a copy: route must not see another reading's result
				r := route(&c, entry, tables, &citations.LinkResult{CitationID: c.ID})
				tl.n++
				switch r.Status {
				case citations.StatusLinkedCAP, citations.StatusLinkedEnglishReports, citations.StatusLinkedCodeReporter:
					tl.src++
					// Only a case found at the cite itself, under the printed
					// name, is evidence of the reporter. A case found by its
					// name elsewhere in the volume is not: a volume of the
					// English Reports reprint holds hundreds of cases, and a
					// common name is in most of them.
					if exactTier(r.MatchTier) &&
						(r.NameCheck == NameFull.String() || r.NameCheck == NameSingle.String() || r.NameCheck == NamePartial.String()) {
						tl.verified++
					}
				case citations.StatusLinkedStub:
					tl.stub++
				default:
					switch r.MatchTier {
					case citations.TierUSNameMismatch, citations.TierUKNameMismatch:
						tl.mismatch++
					case citations.TierUSReporterAbsent, citations.TierUKReporterAbsent, citations.TierUSVolumeAbsent, citations.TierUKVolumeAbsent:
						tl.absent++
					}
				}
			}
			tallies = append(tallies, tl)
		}
		sort.Slice(tallies, func(i, j int) bool {
			a, b := tallies[i], tallies[j]
			if (a.how == "hand") != (b.how == "hand") {
				return a.how == "hand"
			}
			if a.verified != b.verified {
				return a.verified > b.verified
			}
			if a.excess() != b.excess() {
				return a.excess() > b.excess()
			}
			return a.std < b.std
		})
		if len(tallies) == 0 {
			out = append(out, verdict{section: "NOREADING", sp: sp, near: nearJunk})
			continue
		}
		v := verdict{sp: sp, best: tallies[0]}
		if len(tallies) > 1 {
			v.second = tallies[1]
		}
		v.section = judgeProbe(v.best, v.second, baseline[v.best.std])
		out = append(out, v)
	}

	f, err := os.Create(outPath)
	require.NoError(t, err)
	defer f.Close()
	w := bufio.NewWriter(f)
	defer w.Flush()
	if src := os.Getenv("LAW_PROBE_SOURCE"); src != "" {
		fmt.Fprintf(w, "# source: %s\n", src)
	}
	fmt.Fprintln(w, "# section\tcount\tstatus\treporter_found\treporter_standard\tnear\tsampled\tlinked\tname_agrees\tname_differs\tstub\tbaseline_linked_pct\trunner_up\trunner_up_name_agrees\texample\thits\thits_7_pages_on\trunner_up_hits\trunner_up_hits_7_pages_on\tnamed\tpage_8_or_less\tpage_is_a_year\tkey_of_a_reporter")
	sort.SliceStable(out, func(i, j int) bool {
		if out[i].section != out[j].section {
			return out[i].section < out[j].section
		}
		return out[i].sp.n > out[j].sp.n
	})
	counts := map[string][2]int{}
	for _, v := range out {
		c := counts[v.section]
		c[0]++
		c[1] += v.sp.n
		counts[v.section] = c
		ex := ""
		if len(v.sp.raws) > 0 {
			ex = v.sp.raws[0]
		}
		status := "unlisted"
		if v.sp.status == citations.StatusSkippedJunk {
			status = "junk"
		}
		base := baseline[v.best.std]
		named, small, year := v.sp.shape()
		// Whether a junk row for the spelling would contradict a listed
		// spelling of a reporter that reduces to the same canonical form,
		// which would stop the linker reading either (go/linker/spelling.go).
		keyed := 0
		if l := byKey[canonSpelling(v.sp.name)]; l != nil {
			for r := range l.readings {
				if r != "JUNK" && r != "STATUTE" {
					keyed = 1
				}
			}
		}
		fmt.Fprintf(w, "%s\t%d\t%s\t%q\t%q\t%s\t%d\t%d\t%d\t%d\t%d\t%.0f\t%q\t%d\t%q\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\n",
			v.section, v.sp.n, status, v.sp.name, v.best.std, firstNonEmpty(v.best.how, v.near), len(v.sp.cites), v.best.src,
			v.best.verified, v.best.mismatch, v.best.stub, 100*base.srcRate(), v.second.std, v.second.verified, ex,
			v.best.hit, v.best.chance, v.second.hit, v.second.chance, named, small, year, keyed)
	}
	for section, c := range counts {
		t.Logf("%-12s %7d spellings %9d citations", section, c[0], c[1])
	}
}

type probeBaseline struct{ n, src, stub int }

func (b probeBaseline) srcRate() float64 {
	if b.n == 0 {
		return 0
	}
	return float64(b.src) / float64(b.n)
}

func (b probeBaseline) stubRate() float64 {
	if b.n == 0 {
		return 0
	}
	return float64(b.stub) / float64(b.n)
}

// probeTally is what a sample of a spelling's citations did when read as one
// reporter.
type probeTally struct {
	std string
	how string // how the spelling is near the reporter: case, fold, edit, title
	n   int    // citations sampled
	// With the printed names: linked to a source, linked at the cite itself
	// to a case of the printed name, refused for another name, linked to a
	// stub, and missed for want of the reporter or the volume.
	src, verified, mismatch, stub, absent int
	// Without them: cites that are a case's first page or a stub, and the
	// same seven pages on.
	hit, chance int
}

// excess is how many more of the sample's cites are cases than chance would
// make them.
func (t probeTally) excess() int { return t.hit - t.chance }

// aboveChance reports whether the cites are cases far more often than the
// same cites seven pages on: four standard deviations of the count chance
// alone would give. A reporter thick with cases, or a registry of stubs
// thick with cites, is hit a third of the time by any number at all, so the
// measure is the distance from that and not a ratio to it.
func (t probeTally) aboveChance() bool {
	if t.n == 0 {
		return false
	}
	p := float64(t.chance) / float64(t.n)
	if p < 1/float64(t.n) {
		p = 1 / float64(t.n)
	}
	sd := math.Sqrt(float64(t.n) * p * (1 - p))
	if sd < 0.7 {
		sd = 0.7
	}
	return float64(t.excess())/sd >= 4
}

// probeHit reports whether a result is a cite found where it points: a case
// that begins on the page, or a stub.
func probeHit(r *citations.LinkResult) bool {
	switch r.Status {
	case citations.StatusLinkedCAP, citations.StatusLinkedEnglishReports, citations.StatusLinkedCodeReporter:
		return exactTier(r.MatchTier)
	case citations.StatusLinkedStub:
		return true
	}
	return false
}

// judgeProbe decides what a probe's best reading amounts to.
//
// PROPOSED needs the names to bear it out: at least four sampled citations
// whose cite is a case of the printed name, three times as many of them as
// of cites refused for another name, a rate of linking at least half the
// reporter's own, and no other reporter doing a third as well.
//
// PROPOSED_UNNAMED is the same reporter-shaped behaviour where few citations
// carry a name: at least eight of the sample's cites are a case's first
// page, far more than are seven pages on (aboveChance), at half the
// reporter's rate or more.
//
// STUBONLY is a reporter no source holds, where the evidence is that the
// spelling's cites are stubs: cites the corpus already makes five times or
// more under the reporter's listed spellings. Eight such in the sample (five
// for a spelling that differs only in case or in letters the OCR confuses),
// far more than seven pages on.
//
// In all three no other reporter may do a third as well.
func judgeProbe(best, second probeTally, base probeBaseline) string {
	if best.n == 0 {
		return "WEAK"
	}
	rate := float64(best.src) / float64(best.n)
	usual := base.srcRate()
	rival := second.std != "" && second.std != best.std
	aboveChance := best.aboveChance()
	if usual >= 0.05 {
		if best.verified >= 4 && best.verified >= 3*best.mismatch && rate >= 0.5*usual &&
			(!rival || 3*second.verified <= best.verified) {
			return "PROPOSED"
		}
		if best.hit >= 8 && aboveChance && rate >= 0.5*usual && best.mismatch*4 <= best.src &&
			(!rival || 3*second.excess() <= best.excess()) {
			return "PROPOSED_UNNAMED"
		}
		return "WEAK"
	}
	// No source holds the reporter.
	stubRate := float64(best.stub) / float64(best.n)
	enough := 8
	if best.how == "fold" || best.how == "case" {
		enough = 5
	}
	if best.stub >= enough && aboveChance && base.stubRate() > 0 && stubRate >= 0.25*base.stubRate() &&
		(!rival || 3*second.excess() <= best.excess()) {
		return "STUBONLY"
	}
	return "WEAK"
}

type probeSpelling struct {
	name   string
	status string
	n      int
	cites  []citations.UnlinkedCitation
	raws   []string
	seen   map[[2]int]bool
}

// shape counts what the sample looks like apart from any reporter: how many
// of its citations carry a case name the detector read directly, how many
// cite a "page" of eight or less (a regnal ordinal: "4 Will. 4"), and how
// many a "page" that is a year ("of the Companies Act, 1862").
func (sp *probeSpelling) shape() (named, small, year int) {
	for i := range sp.cites {
		c := &sp.cites[i]
		if c.CaseName != "" && c.CaseNameSource == "direct" {
			named++
		}
		if c.Page <= 8 {
			small++
		}
		if c.Page >= 1500 && c.Page <= 1935 {
			year++
		}
	}
	return named, small, year
}

// readHandReadings reads the file of readings given by hand and returns, for
// each spelling given a reporter, that reporter. A line is a spelling, a tab,
// and a decision: ">Std" names a reporter, "=Spelling" the reporter of a
// listed spelling, and anything else (junk, or a reporter the table lacks)
// gives the probe nothing to try.
func readHandReadings(t *testing.T, path string, tables *Tables) map[string]string {
	out := make(map[string]string)
	if path == "" {
		return out
	}
	f, err := os.Open(path)
	require.NoError(t, err)
	defer f.Close()
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := sc.Text()
		if strings.HasPrefix(line, "#") || strings.TrimSpace(line) == "" {
			continue
		}
		p := strings.Split(line, "\t")
		require.GreaterOrEqual(t, len(p), 2, "hand reading without a decision: %q", line)
		switch {
		case strings.HasPrefix(p[1], ">"):
			out[p[0]] = p[1][1:]
		case strings.HasPrefix(p[1], "="):
			e, ok := tables.whitelist[p[1][1:]]
			require.True(t, ok, "hand reading %q copies %q, which the whitelist does not list", p[0], p[1][1:])
			require.NotNil(t, e.ReporterStandard, "hand reading %q copies %q, which is junk", p[0], p[1][1:])
			out[p[0]] = *e.ReporterStandard
		}
	}
	require.NoError(t, sc.Err())
	return out
}

func sortedSpellings(m map[string]*probeSpelling) []string {
	names := make([]string, 0, len(m))
	for n := range m {
		names = append(names, n)
	}
	sort.Slice(names, func(i, j int) bool {
		if m[names[i]].n != m[names[j]].n {
			return m[names[i]].n > m[names[j]].n
		}
		return names[i] < names[j]
	})
	return names
}

// readProbeCites reads the sample: one line for each sampled citation, tab
// separated: reporter_abbr, status, n (the spelling's citations in all),
// volume, page, year, case_name, case_name_source, the citing volume's year,
// raw.
func readProbeCites(t *testing.T, path string) map[string]*probeSpelling {
	f, err := os.Open(path)
	require.NoError(t, err)
	defer f.Close()
	out := make(map[string]*probeSpelling)
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 1<<20), 1<<24)
	for sc.Scan() {
		line := sc.Text()
		if strings.HasPrefix(line, "#") {
			continue
		}
		p := strings.Split(line, "\t")
		if len(p) < 10 {
			continue
		}
		name := unescapeCopy(p[0])
		sp := out[name]
		if sp == nil {
			n, _ := strconv.Atoi(p[2])
			sp = &probeSpelling{name: name, status: p[1], n: n}
			out[name] = sp
		}
		c := citations.UnlinkedCitation{ID: uuid.New(), ReporterAbbr: name, CaseName: unescapeCopy(p[6]), CaseNameSource: p[7]}
		if v, err := strconv.Atoi(p[3]); err == nil {
			c.Volume = &v
		}
		c.Page, _ = strconv.Atoi(p[4])
		if y, err := strconv.Atoi(p[5]); err == nil {
			c.Year = &y
		}
		if y, err := strconv.Atoi(p[8]); err == nil {
			c.SourceYear = &y
		}
		// The same cite counts once. Treatises come in several editions and
		// copies, and a cite they all repeat ("1 Russell, c. 23") would
		// otherwise be the whole sample, and whatever it happens to land on
		// the whole of the evidence.
		key := [2]int{-1, c.Page}
		if c.Volume != nil {
			key[0] = *c.Volume
		}
		if sp.seen == nil {
			sp.seen = make(map[[2]int]bool)
		}
		if sp.seen[key] {
			continue
		}
		sp.seen[key] = true
		sp.cites = append(sp.cites, c)
		if len(sp.raws) < 1 {
			sp.raws = append(sp.raws, unescapeCopy(p[9]))
		}
	}
	require.NoError(t, sc.Err())
	return out
}

// unescapeCopy undoes the escapes of psql's \copy text format that matter in
// a spelling or a name.
func unescapeCopy(s string) string {
	if !strings.Contains(s, `\`) {
		return s
	}
	return strings.NewReplacer(`\\`, `\`, `\t`, " ", `\n`, " ", `\N`, "").Replace(s)
}

// readBaseline reads how each reporter's listed spellings fare now: lines of
// reporter_standard, citations, linked to a source, linked to a stub.
func readBaseline(t *testing.T, path string) map[string]probeBaseline {
	out := make(map[string]probeBaseline)
	if path == "" {
		return out
	}
	f, err := os.Open(path)
	require.NoError(t, err)
	defer f.Close()
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		p := strings.Split(sc.Text(), "\t")
		if len(p) < 4 {
			continue
		}
		var b probeBaseline
		b.n, _ = strconv.Atoi(p[1])
		b.src, _ = strconv.Atoi(p[2])
		b.stub, _ = strconv.Atoi(p[3])
		out[unescapeCopy(p[0])] = b
	}
	return out
}

// foldSpelling reduces a canonical spelling to a skeleton in which the
// letters and digits the OCR takes for one another are the same character.
// It is far too loose to decide anything, and is used only to find the
// reporters worth probing.
func foldSpelling(key string) string {
	s := strings.NewReplacer("rn", "m", "vv", "w", "VV", "W", "li", "h", "cl", "d", "ii", "n", "IL", "H", "II", "H").Replace(key)
	var b strings.Builder
	for _, r := range s {
		switch r {
		case 'l', 'I', '1', 'i', 't', 'f', 'j', '!':
			b.WriteByte('l')
		case 'c', 'e', 'o':
			b.WriteByte('c')
		case 'C', 'G', 'O', '0', 'Q':
			b.WriteByte('C')
		case 'u', 'n':
			b.WriteByte('n')
		case 'h', 'b', 'k':
			b.WriteByte('h')
		case 'S', '5', '8', 'B':
			b.WriteByte('S')
		case 'V', 'Y':
			b.WriteByte('V')
		case 'a', 's':
			b.WriteByte('a')
		default:
			b.WriteRune(r)
		}
	}
	return b.String()
}

// nearSpelling says how two canonical spellings are near, or "" when they
// are not: the same but for case, the same skeleton, or within one edit (two
// for spellings of seven characters or more).
func nearSpelling(a, aFold, b, bFold string) string {
	if d := len(a) - len(b); d > 2 || d < -2 {
		return ""
	}
	if strings.EqualFold(a, b) {
		return "case"
	}
	if aFold == bFold {
		return "fold"
	}
	short := len(a)
	if len(b) < short {
		short = len(b)
	}
	if short < 3 {
		return ""
	}
	budget := 1
	if short >= 7 {
		budget = 2
	}
	if editDistance(a, b, budget) <= budget {
		return "edit"
	}
	return ""
}

func rankHow(how string) int {
	switch how {
	case "case":
		return 0
	case "fold":
		return 1
	case "edit":
		return 2
	}
	return 3
}

// exactTier reports whether a tier is a link made by the cite itself.
func exactTier(tier string) bool {
	switch tier {
	case citations.TierCAPDirect, citations.TierCAPFreelaw, citations.TierCAPAltSpelling, citations.TierCAPFreelawAltSpelling,
		citations.TierCAPSharedName, citations.TierCAPSharedLongest, citations.TierERDirect, citations.TierERSharedName, citations.TierCodeDirect:
		return true
	}
	return false
}

// titleFiller are words of a reporter's title that an abbreviation of it
// leaves out.
var titleFiller = map[string]bool{
	"of": true, "the": true, "and": true, "in": true, "s": true, "reports": true, "report": true, "cases": true,
	"tempore": true, "temp": true, "court": true, "courts": true, "for": true, "new": false,
}

// titleWords are the words of a reporter's title, lower-cased, possessives
// and filler dropped: "Carrington & Payne's Nisi Prius Reports" is
// [carrington payne nisi prius].
func titleWords(title string) []string {
	var out []string
	for _, w := range splitWords(title) {
		if titleFiller[w] {
			continue
		}
		out = append(out, w)
	}
	return out
}

// spellingWords are the words of a spelling that have to be found in a
// title: its runs of letters, lower-cased, without "Rep." and the like. A
// lone word of under three letters names nothing by itself; two initials or
// more do ("J. & W." is Jacob & Walker, among others, and the probe decides
// which).
func spellingWords(spelling string) []string {
	var out []string
	long := false
	for _, w := range splitWords(spelling) {
		switch w {
		case "rep", "reps", "r", "reports", "report", "and", "the", "of", "cas", "cases", "ca":
			continue
		}
		if len(w) >= 3 {
			long = true
		}
		out = append(out, w)
	}
	if !long && len(out) < 2 {
		return nil
	}
	return out
}

// abbreviates reports whether a spelling's words are, in order, beginnings
// of words of a title, the first of them the title's first word: "prec chan"
// abbreviates [precedents chancery], and "b cressw" [barnewall cresswell].
func abbreviates(words, title []string) bool {
	if len(title) == 0 || !strings.HasPrefix(title[0], words[0]) {
		return false
	}
	j := 1
	for _, w := range words[1:] {
		for j < len(title) && !strings.HasPrefix(title[j], w) {
			j++
		}
		if j == len(title) {
			return false
		}
		j++
	}
	return true
}

func firstNonEmpty(a, b string) string {
	if a != "" {
		return a
	}
	return b
}
