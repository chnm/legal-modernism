#!/usr/bin/env python3
r"""Build the whitelist seed migration from the spelling probe's evidence.

TestWhitelistProbe (go/linker/whitelist_probe_test.go) takes every reporter
spelling the linker skips, links a sample of its citations as each reporter
it might be, and writes what happened: how many cites were a case of the
printed name, how many were a case's first page against how many seven pages
on, and which reporter did best. This script decides from that file, and from
the readings given by hand in db/whitelist-hand-readings.tsv, what each
spelling is, and writes

  * the migration that seeds legalhist.whitelist, and
  * db/whitelist-candidates-probe.tsv, which records every decision with the
    evidence for it, the reports the reporters table has no row for, and the
    commonest spellings left undecided.

A spelling becomes one of four things (issue #407):

  reporter  The probe's best reading, where the evidence carries it (sections
            PROPOSED, PROPOSED_UNNAMED and STUBONLY of the probe), or a
            reading given by hand.
  statute   A regnal-year statute ("Geo. III. c.", "H. VIll. c.") goes to the
            Stat. row of its monarch, as migration 20260905120000 did. A
            statute cited any other way goes to one of three rows by the form
            of the citation (issue #503): Stat. at L., Stat. U.S., Stat. Acts.
  junk      Something that is not a report of cases, with what it is in
            whitelist.junk_kind (issue #503): a treatise, a periodical, a
            cross-reference, a date, noise, or a fragment too short to read.
  nothing   Everything else stays as it is, to be read another day, and so
            does a spelling the hand file says to leave.

A spelling the whitelist already calls junk is changed only where the probe
or a hand reading shows it is a reporter, or its form that it is a statute.
Otherwise it stays junk and is given its kind where the rules can tell.

JUNK.tsv lists the whitelist's junk rows, each with the number of citations
skipped for it, so that the ones the probe did not sample (those with under
20 citations) are sorted too:

  \copy (SELECT w.reporter_found, count(cl.citation_id) FROM legalhist.whitelist w LEFT JOIN moml_citations.citations_unlinked cu ON cu.reporter_abbr = w.reporter_found LEFT JOIN moml_citations.citation_links cl ON cl.citation_id = cu.id AND cl.status = 'skipped_junk' WHERE w.junk GROUP BY 1) TO 'whitelist-junk.tsv'

Usage: build-whitelist-probe-migration.py PROBE.tsv HAND.tsv JUNK.tsv OUT.sql CANDIDATES.tsv
"""
import ast
import math
import re
import sys

PROBE, HAND, JUNK, OUT_SQL, OUT_TSV = sys.argv[1:6]

# --- regnal-year statutes ----------------------------------------------------

# A monarch's name as the OCR leaves it. Each maps to the statute row of its
# family. Only spellings that go on to an ordinal or a chapter marker count,
# because Will., Edw., Jac., Car. and Hen. are also reporters and names.
MONARCHS = [
    (r"(?:Vict?|Vic[lt]?|Vie[lt]?|Viet|Viot|Vicl|Vlct|Ylct|Yict|Tict|Victoria|Viet[.,]?|V)", "Stat. Vict."),
    (r"(?:G[ce]o|Goo|Gco|Geo(?:rge)?|Gee|Qeo|G)", "Stat. Geo."),
    (r"(?:W(?:ill?|m|il)|Wm|William|Wi[ln]|VVill|Will)", "Stat. Will."),
    (r"(?:Ed(?:w|ward)?|Edvw|Edw|E[dl]w?|E)", "Stat. Edw."),
    (r"(?:Ja[ce]|Jac|James)", "Stat. Jac."),
    (r"(?:Car|Chas?|Charles|C)", "Stat. Car."),
    (r"(?:H(?:en(?:ry)?)?|IIen|Hlen|lien|Ilen)", "Stat. Hen."),
    (r"(?:Eliz(?:abeth)?|Elis|El)", "Stat. Eliz."),
    (r"(?:Ann(?:e|ae|ce)?|Anna)", "Stat. Anne"),
    (r"(?:Ric(?:h(?:ard)?)?|R)", "Stat. Ric."),
]
ORD = r"(?:[IVXl1]{1,5}|[1-9]|Ill|IIl|IlI|lII|IH|HI|Il|II|lI|ll|TV|IY|VIH|VIll|VIIl|Vl|Yl|YI|II1|111|11)"
CHAP = r"(?:c|cap|ch|chap|e|o|st|stat|sess)"
SEP = r"(?:[.,]{1,2} ?| )"
RE_REGNAL = []
for pat, fam in MONARCHS:
    # Monarch, ordinal, chapter marker:  "Geo. III. c."  "G. Ill. c."  "Hen. VIII., cap."
    RE_REGNAL.append((re.compile(r"^(?:and |& )?%s%s%s%s,? ?%s[.,]?$" % (pat, SEP, ORD, SEP, CHAP)), fam))
    # A monarch's name of three letters or more and a chapter marker: "Vict. c."  "Eliz. cap."
    long = re.sub(r"\|[A-Z]\)$", ")", pat)
    RE_REGNAL.append((re.compile(r"^(?:and |& )?%s%s,? ?%s[.,]?$" % (long, SEP, CHAP)), fam))
RE_WM = re.compile(r"^(?:W|Will|Wm)[.,]? ?(?:&|and) ?M(?:ary)?[.,]{0,2} ?(?:c|cap|ch|chap|st|stat|sess)[.,]?$")
RE_PM = re.compile(r"^(?:P|Ph|Phil)[.,]? ?(?:&|and) ?M(?:ary)?[.,]{0,2} ?(?:c|cap|ch|chap|st|stat|sess)[.,]?$")


def regnal(s):
    for rx, fam in RE_REGNAL:
        if rx.match(s):
            return fam
    if RE_WM.match(s):
        return "Stat. W. & M."
    if RE_PM.match(s):
        return "Stat. Ph. & M."
    return None


# --- other statutes -----------------------------------------------------------

RE_STATUTE = re.compile(
    r"""(?x)
    ^of\ (?:the\ |an\ |that\ |this\ |said\ )?(?:[A-Z][\w'.,&-]*\ ){0,7}(?:Acts?|Code|Statutes?|Laws|Ordinance|Constitution|Charter|Regulations?|Rules|Bill|Order|Treaty)\b
    | ^of\ (?:the\ )?(?:Act|Laws|Statutes|Code|Revised|General|Public|Compiled|Consolidated|Political|Civil|Penal|Criminal|Practice)\b
    | ^(?:of\ )?(?:the\ |an\ |that\ |this\ |said\ )?(?:acts?|laws|statutes?|code|constitution)\ of\b
    | ^\(?(?:R|G|P)\.\ ?S\.?,?$
    | \b(?:Stat(?:s|utes)?\.?\ at\ (?:L|Large))
    | ^(?:U\.?\ ?S\.?\ )?(?:Rev(?:ised)?\.?\ ?|Gen(?:eral)?\.?\ ?|Comp(?:iled)?\.?\ ?|Pub(?:lic)?\.?\ ?|Cons(?:ol)?\.?\ ?|Ann(?:otated)?\.?\ ?|Sess(?:ion)?\.?\ ?|Priv(?:ate)?\.?\ ?|Local\ ?)+(?:St(?:at)?s?|Statutes|Laws?|L|Code|Acts?|S)\b
    | ^(?:(?:[A-Z][a-z]*\.?\ ){0,3})(?:Rev(?:ised)?\.\ ?St(?:at)?s?|Gen(?:eral)?\.\ ?St(?:at)?s?|Comp(?:iled)?\.\ ?(?:St(?:at)?s?|Laws)|Sess(?:ion)?\.\ ?(?:Laws|Acts)|Pub(?:lic)?\.\ ?(?:Laws|Acts|St(?:at)?s?)|Code\ (?:Civ|Proc|Pr|Crim|Pub|Gen)|(?:Civ|Pol|Pen|Prob)\.\ ?Code|Laws\ (?:of\ )?\d*)
    | ^(?:Laws|Acts|Statutes|Stats?|Code|Const|Constitution|Act|Ord|Ordinance|Stat\.\ L)\b[.,]?(?:\ (?:of|c|ch|chap|p|pp|sec|sect|s|art|tit)\b[.,]?)*$
    | \b(?:Laws|Acts|Sess\.\ Laws|Pub\.\ Acts|Code|Stats?\.?|Statutes|R\.\ S|Rev\.\ St(?:at)?s?|Gen\.\ St(?:at)?s?|Comp\.\ St(?:at)?s?|Const|Burns|Hurd|Starr\ &\ C|Mansf|Sand\.\ &\ H|Kirby|Ballinger|Pierce|Rem\.\ &\ Bal|Throop|Bliss|Wag|Batts|Sayles|Shannon|Mill\.\ &\ V|How\.\ Ann|Purd|Brightly|Bright)[.,]?\ ?(?:Dig|St|Ann|Code|Laws)?[.,]?\ ?(?:c|ch|chap|s|sec|sect|ss|art|tit|p|pp|§)[.,]?$
    """
)

# Which row a statute not cited by regnal year belongs to. The Statutes at
# Large are cited by volume and page, and "12 Stat. 657" means nothing else.
RE_AT_LARGE = re.compile(r"\bStat(?:s|utes)?\.?,? at (?:L|Large)\b|\bSt\.? at (?:L|Large)\b|\bStat\.? Larg|^(?:U\.? ?S\.? )?Stat(?:s|utes)?\.?,?$")
# A revision, a code, a constitution, session laws, or an act cited by its
# date is American usage; a short title ("the Companies Act, 1862") British.
RE_AMERICAN = re.compile(
    r"\b(?:Rev|Revised|Gen|General|Comp|Compiled|Pub|Public|Sess|Session|Consol|Priv|Local|Annotated)\b"
    r"|\b(?:Laws?|Code|Const|Constitution|R\. ?S|R\. ?St|G\. ?S|P\. ?S|Stat\. L|Purd|Burns|Hurd|Starr|Mansf|Kirby|Ballinger|Pierce|Throop|Bliss|Wag|Batts|Sayles|Shannon|Brightly|Bright|Congress|Cong)\b"
    r"|\b[Aa]cts? of (?:the )?(?:(?:%s)[a-z]*|Congress|Assembly)\b|\bacts? of\b|\blaws of\b|^The [Aa]ct of$"
    r"|\bRevenue Act of\b|\bPractice Act\b|\bN\. ?Y\b|\bNew York\b|\bEquity Rule" % "Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec"
)


def statute_row(t):
    if RE_AT_LARGE.search(t):
        return "Stat. at L."
    if RE_AMERICAN.search(t):
        return "Stat. U.S."
    return "Stat. Acts"


# --- treatises, abridgments, digests, encyclopedias --------------------------

# What may follow the word that marks a treatise: a pointer into it.
TAIL = r"(?:[.,]?\ (?:B|b|c|ch|chap|p|pp|s|ss|sec|sect|tit|pl|vol|n|note|lib|pt|part|§|\*|App|app|ed|Ed|by\ \w+|\(\w+\.?\)|\d\w*\ ed|\w+\.?\ ed))*[.,]?$"

# Words that, ending a spelling, mark a treatise, abridgment, digest or
# encyclopedia whatever author comes before them. Each is a word no series of
# reports ends in. Words that reports do end in ("Pr." for the Practice
# Reports, "Eq." for the equity reports, "Adm.", "Ex.", "N. P.", "P. C.",
# "Jur.", "Notes", "Tr.") are left to the author rules below.
RE_TREATISE_END = re.compile(
    r"""(?x)
    (?:^|[\s.,])(?:Abr|Abridg|Abridgment|Ab|Inst|Instit|Institutes?|Litt?|Pl|PI|Plead|Pleadings?|Ev|Evid|Evidence
      |Eq\.?\ Jur|Eq\.?\ Pl|Eq\.?\ PI|Cyc|Ency|Encyc|Encycl|Dict|Maxims|Max|Elem|Treatise|Lect|Lectures?
      |Bailm|Bailments|Agency|Contr|Contracts|Cont|Torts|Wills|Exrs|Ex'rs|Executors|Trusts|Mortg|Mortgages|Insurance
      |Partn|Partnership|Negligence|Neg|Damages|Dam|Estoppel|Judgm|Judgments|Limitations|Uses|Powers|Pow|Abst
      |Tenures|Remainders|Devises|Estates|Injunctions|Nuisances|Bills|Notes\ &\ B|Neg\.\ Inst|Pand|Pandects
      |Crim\.?\ Law|Cr\.?\ Law|Cr\.?\ L|Crim\.?\ L|Crim\.?\ Proc|Cr\.?\ Proc|Const\.?\ Lim|Const\.?\ Law
      |Mun\.?\ Corp|Priv\.?\ Corp|Real\ Prop|R\.\ Prop|Pers\.?\ Prop|Dom\.?\ Rel|Confl\.?\ Laws|Confl\.?\ L|Stat\.?\ Constr
      |V\.\ ?&\ ?P|Vend|Vendors|Nat\.?\ Brev|Reg\.?\ Brev|Shep\.?\ T|Shep\.?\ Touch|Touch|Touchst|Forms|Entries|Entr
      |Conv|Conveyancing|Sales|Fines|Slander|Libel|Leases|Crimes|Shipping|Abbott\ on\ Ship)"""
    + TAIL
)
# Commentaries, unless the word is a commission's ("Cal. Ind. Acc. Com.").
RE_COMM = re.compile(r"(?:^|[\s.,])(?:Comm?|Com[mn]|Corn|Coin|Comment|Commentaries)(?:[.,]?\ (?:Dig|Lect))?" + TAIL)
RE_COMMISSION = re.compile(r"\b(?:Ind|Acc|Ace|Dec|Int|Inters|Interst|R\.\ ?R|Ry|Corp|Serv|Util|Ins|Tax|I\.\ ?C|S\.\ ?C|Pub|Civ|Cas|Rep|Pat|Land|Trade|Fed|Sup|Ct|App)\b")
# Digests, unless it is the Weekly Digest, which reports cases.
RE_DIGEST = re.compile(r"(?:^|[\s.,])(?:Dig|Digest)" + TAIL)
RE_WEEKLY = re.compile(r"\b(?:Weekly|Wkly|Wk|W|W\.\ ?R|N\.\ ?Y)\b")
# Practice, unless it is the Practice Reports.
RE_PRACTICE = re.compile(r"^(?:Tidd|Arch|Archb|Archbold|Sell|Sellon|Rob|Burr|Burrill|Dunl|Dunlap|Grah|Graham|Barb|Barbour|Dan|Daniell|Smith|Lube|Ferg|Impey|Lee|Chit|Chitty|Wait|Till\.?\ ?&\ ?Sh|Bing|Boote|Crompt|Hands|Petersd|Lush|Chit\.\ Arch|Troub\.\ &\ H|Paine\ &\ D|Whitt|Harr|Newl|Hinde|Hoffm|Blake|Van\ Sant|Stephen|Steph)[.,']*s?\ (?:Ch\.?\ |Chanc\.?\ |K\.\ ?B\.?\ |Eq\.?\ |C\.\ ?P\.?\ |N\.\ ?Y\.?\ |Sup\.?\ Ct\.?\ )?(?:Pr|Prac|Pract|Practice)" + TAIL)
RE_PLEAS = re.compile(r"^(?:Hawk|Hawkins|Hale|East|Fost|Foster|Russ|Russell|Stamf|Staund|Pult)[.,']*s?\ (?:P\.?\ ?C|PI\.?\ ?C|C\.\ ?L|Cr|Crown\ Law|on\ Cr)" + TAIL)
RE_NISI = re.compile(r"^(?:Bull|Bul|Buller|B|Selw|Selwyn|Sel|Arch|Archb|Steph|Rosc|Roscoe)[.,']*s?\ N\.?\ ?P" + TAIL)
RE_EQUITY = re.compile(r"^(?:Story|Sto|Fonbl|Fonb|Jer|Jeremy|Pom|Pomeroy|Spence|Adams|Bisph|Snell|Willard|Beach|Mitf|Mitford|Redesd|Mits)[.,']*s?\ Eq" + TAIL)
RE_ON = re.compile(r"\b[A-Z][\w'.]*,?\ on\ (?:the\ )?[A-Z]")


def treatise(t):
    if RE_ON.search(t) or RE_TREATISE_END.search(t):
        return True
    if RE_COMM.search(t) and not RE_COMMISSION.search(RE_COMM.sub("", t)):
        return True
    if RE_DIGEST.search(t) and not RE_WEEKLY.search(t):
        return True
    return bool(RE_PRACTICE.match(t) or RE_PLEAS.match(t) or RE_NISI.match(t) or RE_EQUITY.match(t))


RE_PERIODICAL = re.compile(
    r"""(?x)
    \b(?:L(?:aw)?\.?\ ?Rev(?:iew)?|L\.\ ?Q\.\ ?R(?:ev)?|Law\ Quar(?:t)?(?:erly)?(?:\ Rev(?:iew)?)?|Law\ Mag(?:azine)?|L\.\ ?Mag|Law\ Reg(?:ister)?|L\.\ ?Reg|Law\ Jour(?:nal)?$|Law\ Notes|Green\ Bag|Cent(?:ral)?\.?\ L(?:aw)?\.?\ J(?:our)?|Alb(?:any)?\.?\ L(?:aw)?\.?\ J(?:our)?|Am(?:er)?\.?\ L(?:aw)?\.?\ (?:Rev|Reg|J|Jour)|Harv(?:ard)?\.?\ L(?:aw)?\.?\ R(?:ev)?|Yale\ L(?:aw)?\.?\ J|Col(?:um)?(?:bia)?\.?\ L(?:aw)?\.?\ R(?:ev)?|Mich\.?\ L(?:aw)?\.?\ R(?:ev)?|Va\.?\ L(?:aw)?\.?\ (?:Reg|J)|So(?:uth)?(?:ern)?\.?\ L(?:aw)?\.?\ (?:Rev|J)|Jurid(?:ical)?\.?\ (?:Rev|Soc)|Law\ Times$|Sol(?:ic)?\.?\ J(?:our)?(?:nal)?|Quar(?:t)?(?:erly)?\.?\ Rev(?:iew)?|Edin(?:b)?(?:urgh)?\.?\ Rev|Fed(?:eralist)?,?\ No|The\ Federalist)\b
    """
)

# --- dates, cross-references, noise -----------------------------------------

MONTHS = r"(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|June?|July?|Aug(?:ust)?|Sep(?:t(?:ember)?)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?|Juno|Jnne|Jnly|Angust|Sopt|Octobor|Novembor|Decembor|Mich(?:aelmas)?|Hil(?:ary)?|Trin(?:ity)?|East(?:er)?|Martinmas|Whitsunday|Candlemas|Lammas)"
RE_DATE = re.compile(r"^(?:of |day of |th |st |nd |rd |d )?(?:of )?%s[.,]?(?: Term| T| Sess(?:ion)?| Vac)?[.,]?(?: A\.? ?D)?[.,]?$" % MONTHS)
RE_DATE2 = re.compile(r"^(?:A\.? ?D|Anno|anno|A\. ?C)[.,]?$|^(?:day|days|months?|years?|weeks?|hours?)(?: of| and| after| from| before)?$|^(?:th|st|nd|rd)(?: day)?(?: of)?$")

RE_CROSSREF = re.compile(
    r"""(?x)
    ^(?:and\ |see\ |See\ |cf\.?\ |Cf\.?\ |\()?(?:ante|Ante|supra|Supra|infra|Infra|post|Post|ibid|Ibid|vide|Vide|ubi\ sup(?:ra)?|et\ seq|seq|passim)[.,]?(?:\ (?:p|pp|pl|s|ss|sec|sect|n|note|vol|c|ch|chap|§|at|page|pages)[.,]?)*\)?$
    | ^(?:and\ |to\ |at\ |on\ |in\ |from\ |see\ |See\ |also\ |\()?(?:p|pp|pag|page|pages|pl|plac|placit(?:um)?|s|ss|sec|secs|sect|sects|section|sections|Sec|SEC|Sect|SECT|Section|SECTION|§|§§|n|nn|note|notes|Note|NOTE|No|Nos|NO|no|nos|num|vol|vols|Vol|VOL|c|ch|cap|chap|chapter|Chap|CHAP|Chapter|CHAPTER|art|arts|Art|ART|article|Article|ARTICLE|tit|Tit|title|Title|TITLE|lib|Lib|book|Book|BOOK|bk|Bk|pt|Pt|part|Part|PART|par|pars|para|paragraph|cl|clause|Clause|rule|rules|Rule|RULE|Rules|order|Order|ORDER|Ord|form|Form|FORM|Forms|Sched(?:ule)?|sched(?:ule)?|App(?:endix)?|app(?:endix)?|line|lines|col|cols|fol|fo|ed|edit|edition|Ed|Edit|subd|subdiv|subs|subsec|subsect|sub-s|sub-sec|sub-sect|Lect|Lecture|LECTURE|Case|Cases|case|cases|CASE|Count|count|Item|item|Class|class|Table|table|Fig|fig|Plate|plate|Exhibit|Question|Answer)[.,:]?(?:\ (?:of|to|and|&|at|in|p|pp|s|ss|sec|sect|n|note|c|ch|chap|No|Nos|vol|cl|art|tit|r|Ord|Order|Rule)[.,]?)*\)?$
    """
)

# The same citation again: "Ib.", "Id.", and what the OCR makes of them.
RE_IDEM = re.compile(r"^\(?(?:[IiLl1]b(?:id)?|[IiLl1]d(?:em)?)[.,]?(?:\ (?:p|pp|s|ss|sec|sect|n|note|c|ch|at)[.,]?)*\)?$")
# Words of the sentence that fell between two numbers.
RE_STOPWORDS = re.compile(r"""(?x)
    ^(?:and|or|to|at|in|on|of|by|for|from|with|the|see|See|also|per|than|as|is|was|are|were|be|been|not|no|a|an|if|it|its|his|her|their|this|that|these|those|which|who|whom|but|nor|so|then|when|where|upon|under|after|before|between|within|about|above|below|over|into|until|till|since|during|against|among|only|some|any|each|every|all|both|such|other|more|less|least|most|much|many|few|one|two|three|four|five|six|seven|eight|nine|ten|twenty|thirty|forty|fifty|hundred|thousand|first|second|third|next|last|same|said|aforesaid|and\ \w+|or\ \w+|to\ \w+|of\ \w+|in\ \w+|at\ \w+)\.?$
    """)

RE_MONEY = re.compile(
    r"""(?x)
    ^(?:per\ cent|percent|per\ centum|per\ annum|per\ ann|per\ diem|per\ acre|per\ ton|per\ week|per\ month|per\ day|per\ head|per\ share|per\ mile|l|s|d|L|£|\$|dollars?|cents?|pounds?|shillings?|pence|guineas?|francs?|marks?|rupees?|acres?|miles?|feet|ft|inches|in|yards?|yds?|tons?|lbs?|cwt|bushels?|barrels?|bales?|gallons?|shares?|bonds?|bags?|boxes|cases\ of|casks?|hogsheads?|hhds?|pieces?|head\ of|per)\.?(?:\ (?:of|and|per|each|a|an|the|in|at|to|for)\b.*)?$
    """
)



RE_FRAGMENT_LETTER = re.compile(r"^[A-Z]\.?$")
RE_REPORTING_PERIODICAL = re.compile(r"^(?:Am|Amer|American|Alb|Albany|Ins|Sol|Solic|Jurid|Ir|Irish|Leg|Law J|Law T|Luz|Lanc|Va|Cent|Central|Crim|Cr|Chic|Pittsb|Leg)\b")


def letters(s):
    return sum(c.isalpha() for c in s)


def prose(s):
    """Lower-case words of ordinary prose: 'proof of', 'cents to', 'costs'."""
    words = re.findall(r"[A-Za-z]+", s)
    if not words or any(w[0].isupper() for w in words):
        return False
    return len(words) >= 2 and sum(len(w) for w in words) >= 6


JUNK_KINDS = ("treatise", "periodical", "crossref", "date", "noise", "fragment")


def classify(s):
    """What a spelling is, if it is not a reporter: (kind, statute row)."""
    t = s.strip()
    fam = regnal(t)
    if fam:
        return ("regnal", fam)
    if RE_STATUTE.search(t) or RE_AT_LARGE.search(t):
        return ("statute", statute_row(t))
    # A law review or magazine, but not one of those that also reported cases
    # and have a row in legalhist.reporters (the American Law Register, the
    # Albany Law Journal, the Solicitors' Journal): those are for the probe.
    if RE_PERIODICAL.search(t) and not RE_REPORTING_PERIODICAL.match(t):
        return ("periodical", "")
    if treatise(t):
        return ("treatise", "")
    if RE_DATE.match(t) or RE_DATE2.match(t):
        return ("date", "")
    if RE_IDEM.match(t) or RE_CROSSREF.match(t):
        return ("crossref", "")
    if RE_STOPWORDS.match(t) or RE_MONEY.match(t) or prose(t):
        return ("noise", "")
    # One letter or none, with whatever punctuation the OCR left round it.
    # A lone capital is left alone: "D.", "M." and "R." are how the Session
    # Cases are cited.
    if letters(t) < 2 and not RE_FRAGMENT_LETTER.match(t):
        return ("fragment", "")
    return None


# --- the probe's file ---------------------------------------------------------

COLS = ["section", "count", "status", "found", "std", "near", "sampled", "linked", "agrees", "differs",
        "stub", "baseline", "runner_up", "ru_agrees", "example", "hits", "chance", "ru_hits", "ru_chance",
        "named", "small_page", "year_page", "keyed"]
QUOTED = {"found", "std", "runner_up", "example"}
TEXT = {"section", "status", "near"} | QUOTED


def lit(s):
    try:
        return ast.literal_eval(s)
    except Exception:
        return s.strip('"')


rows = []
source = ""
with open(PROBE, encoding="utf-8") as fh:
    for line in fh:
        line = line.rstrip("\n")
        if line.startswith("# source:"):
            source = line[len("# source:"):].strip()
        if line.startswith("#") or not line:
            continue
        p = line.split("\t")
        if len(p) < len(COLS):
            continue
        r = {}
        for name, v in zip(COLS, p):
            r[name] = lit(v) if name in QUOTED else (v if name in TEXT else int(float(v)))
        rows.append(r)

hand = {}
with open(HAND, encoding="utf-8") as fh:
    for line in fh:
        line = line.rstrip("\n")
        if line.startswith("#") or not line.strip():
            continue
        p = line.split("\t")
        hand[p[0]] = p[1]


def z(r):
    """How far the cites' hits stand above the same cites seven pages on."""
    n = max(r["sampled"], 1)
    p = max(r["chance"], 1) / n
    sd = max(math.sqrt(n * p * (1 - p)), 0.7)
    return (r["hits"] - r["chance"]) / sd


def reporter_like(r):
    """Any sign that the spelling's cites are cases of some reporter."""
    return r["agrees"] >= 3 or (r["hits"] >= 5 and z(r) >= 3)


def evidence(r):
    if not r["std"]:
        return ""
    e = "%d/%d linked, name agrees %d, differs %d, first pages %d against %d by chance" % (
        r["linked"], r["sampled"], r["agrees"], r["differs"], r["hits"], r["chance"])
    if r["stub"]:
        e += ", stubs %d" % r["stub"]
    return e


# --- decisions ------------------------------------------------------------------

REGNAL_ROWS = {"Stat. Anne", "Stat. Car.", "Stat. Edw.", "Stat. Eliz.", "Stat. Geo.", "Stat. Hen.", "Stat. Jac.",
               "Stat. Ph. & M.", "Stat. Ric.", "Stat. Vict.", "Stat. Will.", "Stat. W. & M."}
STATUTE_ROWS = REGNAL_ROWS | {"Stat. at L.", "Stat. U.S.", "Stat. Acts"}

# (row, decision, target, why). The decisions: "reporter" and "statute" give
# the spelling a reading; "junk" adds it as junk of a kind; "kind" says what
# kind a spelling the whitelist already calls junk is.
decided = []
pending = []   # (row, proposed reporter)
doubted = []   # hand readings the evidence is against
left = []      # undecided rows


def not_a_report(r, kind, target, why):
    """Record that a spelling is junk of a kind, new or already junk."""
    decided.append((r, "kind" if r["status"] == "junk" else "junk", target, why))


for r in rows:
    sp, junk_now = r["found"], r["status"] == "junk"
    h = hand.get(sp)
    if h:
        if h == "leave":
            left.append(r)
            continue
        if h.startswith("new:"):
            pending.append((r, h[4:]))
            continue
        if h.startswith("junk:"):
            if h[5:] not in JUNK_KINDS:
                sys.exit("hand reading for %r: no such kind of junk as %r" % (sp, h[5:]))
            not_a_report(r, "junk", h[5:], "by hand")
            continue
        # A statute row links nothing, so there is nothing to probe. For a
        # regnal year what can be checked is that the "page" is a regnal
        # ordinal ("4 Will. 4").
        if h[0] == ">" and h[1:] in STATUTE_ROWS:
            if h[1:] in REGNAL_ROWS and r["small_page"] * 10 < r["sampled"] * 7 and not re.search(r"\b(?:c|cap|ch|st|e|o)[.,]?$", sp):
                r["std"] = h[1:]
                doubted.append((r, "under 70%% of its cites have a regnal ordinal for a page (%d of %d)" % (r["small_page"], r["sampled"])))
                continue
            decided.append((r, "statute", h[1:], "by hand"))
            continue
        # A reporter, named or copied from a listed spelling; the probe put
        # it first, so r["std"] is the reporter and the tallies are its own.
        if r["near"] != "hand" or not r["std"]:
            sys.exit("hand reading for %r was not probed: is it in the hand file the probe read?" % sp)
        if r["differs"] >= 3 and r["differs"] > r["agrees"]:
            doubted.append((r, "more of its cites are cases of another name (%d) than of the printed one (%d)" % (r["differs"], r["agrees"])))
            continue
        if r["ru_hits"] - r["ru_chance"] > 2 * max(r["hits"] - r["chance"], 0) + 6:
            doubted.append((r, "%s fits its cites better (%d first pages against %d by chance)" % (r["runner_up"], r["ru_hits"], r["ru_chance"])))
            continue
        decided.append((r, "reporter", r["std"], "by hand"))
        continue

    if r["section"] in ("PROPOSED", "PROPOSED_UNNAMED", "STUBONLY"):
        # A spelling the whitelist calls junk was called that by someone, so
        # it is taken back only on the strongest evidence: names.
        if junk_now and not (r["section"] == "PROPOSED" and r["agrees"] >= 8):
            left.append(r)
            continue
        decided.append((r, "reporter", r["std"], {"PROPOSED": "names agree", "PROPOSED_UNNAMED": "first pages", "STUBONLY": "stubs"}[r["section"]]))
        continue

    k = classify(sp)
    if not k:
        left.append(r)
        continue
    kind, row = k
    if kind == "regnal":
        decided.append((r, "statute", row, "regnal form"))
        continue
    # The rules read the spelling; these read the citations, and overrule them.
    if reporter_like(r):
        left.append(r)
        continue
    named = r["named"] / max(r["sampled"], 1)
    limit = {"treatise": 0.8, "statute": 0.8, "periodical": 0.8, "fragment": 2.0}.get(kind, 0.5)
    if not junk_now:
        # A row for it would contradict a listed spelling of a reporter that
        # reduces to the same canonical form, and stop the linker reading either.
        if r["keyed"] or named >= limit:
            left.append(r)
            continue
    if kind == "statute":
        decided.append((r, "statute", row, "form"))
    else:
        not_a_report(r, "junk", kind, "rule")

# The whitelist's junk rows the probe did not sample, which are the ones with
# few citations or none. There are no citations to overrule the rules.
probed = {r["found"] for r in rows}
with open(JUNK, encoding="utf-8") as fh:
    for line in fh:
        p = line.rstrip("\n").split("\t")
        if len(p) < 2 or p[0] in probed:
            continue
        r = {"found": p[0], "count": int(p[1]), "status": "junk", "std": "", "sampled": 0, "named": 0, "example": "",
             "linked": 0, "agrees": 0, "differs": 0, "hits": 0, "chance": 0, "stub": 0, "section": "", "unprobed": True}
        h = hand.get(p[0])
        if h:
            sys.exit("hand reading for %r, which the probe did not sample" % p[0])
        k = classify(p[0])
        if not k:
            continue
        kind, row = k
        if kind in ("regnal", "statute"):
            decided.append((r, "statute", row, "regnal form" if kind == "regnal" else "form"))
        else:
            decided.append((r, "kind", kind, "rule"))

# --- report ---------------------------------------------------------------------


def tally(items):
    out = {}
    for r, decision, target, why in items:
        key = (decision, target if decision in ("junk", "kind") else why, r["status"])
        c = out.setdefault(key, [0, 0])
        c[0] += 1
        c[1] += r["count"]
    return out


print("decided:")
for key, c in sorted(tally(decided).items()):
    print("  %-9s %-12s %-9s %6d spellings %9d citations" % (key + tuple(c)))
print("pending a reporter row: %d spellings, %d citations" % (len(pending), sum(r["count"] for r, _ in pending)))
print("left undecided: %d spellings, %d citations" % (len(left), sum(r["count"] for r in left)))
if doubted:
    print("hand readings the evidence is against (not seeded):")
    for r, why in sorted(doubted, key=lambda x: -x[0]["count"]):
        print("  %6d  %-24s -> %-16s %s" % (r["count"], r["found"], r["std"], why))

# --- the migration --------------------------------------------------------------


def q(s):
    return "'" + s.replace("'", "''") + "'"


def clean(s):
    return re.sub(r"\s+", " ", s).strip()


def order(items):
    return sorted(items, key=lambda x: (-x[0]["count"], x[0]["found"]))


ins_rep = order([d for d in decided if d[1] == "reporter" and d[0]["status"] != "junk"])
upd_rep = order([d for d in decided if d[1] == "reporter" and d[0]["status"] == "junk"])
ins_stat = order([d for d in decided if d[1] == "statute" and d[0]["status"] != "junk"])
upd_stat = order([d for d in decided if d[1] == "statute" and d[0]["status"] == "junk"])
ins_junk = order([d for d in decided if d[1] == "junk"])
upd_kind = order([d for d in decided if d[1] == "kind"])


def total(items):
    return sum(d[0]["count"] for d in items)


def by_target(items):
    out = {}
    for d in items:
        c = out.setdefault(d[2], [0, 0])
        c[0] += 1
        c[1] += d[0]["count"]
    return sorted(out.items(), key=lambda kv: -kv[1][1])


sql = []
w = sql.append
w("-- migrate:up")
w("SET ROLE = law_admin;")
w("")
w("-- Seed legalhist.whitelist with the spellings the linker skipped that a probe")
w("-- of their own citations, or a reading by hand, shows to be a reporter, a")
w("-- statute, or something that is not a report at all (issue #407).")
w("--")
w("-- Earlier rounds proposed a spelling when it looked like a listed one, and had")
w("-- to set most of them aside for review: \"Out.\" is one letter from \"Ont.\" and")
w("-- is also Outerbridge. This round asks the citations. TestWhitelistProbe")
w("-- (go/linker/whitelist_probe_test.go) takes each skipped spelling with 20")
w("-- citations or more, finds the reporters whose listed spellings or titles it")
w("-- resembles, and links a sample of up to 40 of its citations as each of them.")
w("-- A spelling is seeded as a reporter when")
w("--")
w("--   * at least four sampled cites are a case of the name printed with the")
w("--     citation, three times as many as are a case of another name, and it")
w("--     links at half the reporter's usual rate or more (\"names agree\"); or")
w("--   * few of its citations carry a name, and its cites are the first pages of")
w("--     cases far more often than the same cites seven pages on (\"first")
w("--     pages\"); or")
w("--   * the reporter is one no source holds, and its cites are stubs, cites the")
w("--     corpus already makes five times or more, far more often than the same")
w("--     cites seven pages on (\"stubs\");")
w("--")
w("-- and no other reporter does a third as well. Where these readings could be")
w("-- compared with the reading of the same pages by an LLM, 97 in 100 agree.")
w("-- db/whitelist-hand-readings.tsv holds the readings given by hand, each probed")
w("-- the same way and dropped where the citations contradicted it.")
w("--")
w("-- build-whitelist-probe-migration.py sorts what is not a reporter by the form")
w("-- of the spelling, and leaves a spelling alone when its citations behave like")
w("-- a reporter's or mostly carry case names. A statute goes to a statute row:")
w("-- its monarch's for a regnal year, and for any other the row the last")
w("-- migration added for its form (issue #503). The rest is junk, with what it")
w("-- is in junk_kind, the column the migration before that added. The same")
w("-- rules are run over the rows the whitelist already called junk: those that")
w("-- are statutes move to the statute rows, and the others are given their kind")
w("-- where the rules can tell, and left NULL where they cannot.")
w("--")
w("-- Every decision about a probed spelling, with its evidence, is in")
w("-- db/whitelist-candidates-probe.tsv.")
w("--")
w("-- Probed from %s." % (source or "moml_citations.citations_unlinked"))
w("--")
w("--   %6d spellings read as reporters              %9d citations" % (len(ins_rep), total(ins_rep)))
w("--   %6d junk spellings that are reporters        %9d citations" % (len(upd_rep), total(upd_rep)))
w("--   %6d spellings read as statutes               %9d citations" % (len(ins_stat), total(ins_stat)))
w("--   %6d junk spellings that are statutes         %9d citations" % (len(upd_stat), total(upd_stat)))
for row, c in by_target(ins_stat + upd_stat):
    w("--            %-14s %6d spellings %9d citations" % (row, c[0], c[1]))
w("--   %6d spellings that are not reports           %9d citations" % (len(ins_junk), total(ins_junk)))
for kind, c in by_target(ins_junk):
    w("--            %-14s %6d spellings %9d citations" % (kind, c[0], c[1]))
w("--   %6d junk spellings given their kind          %9d citations" % (len(upd_kind), total(upd_kind)))
for kind, c in by_target(upd_kind):
    w("--            %-14s %6d spellings %9d citations" % (kind, c[0], c[1]))
w("--")
w("-- Nothing links until the linkers are rerun (./scripts/pipeline.sh --from")
w("-- truncate-links, and the same with --corpus cap, since both read this")
w("-- table). A spelling read as a reporter no source holds links to the stubs")
w("-- the registry already has; make db-stubs adds the cites it lacks.")
w("")


def values(items, cols):
    out = []
    for i, (r, decision, target, why) in enumerate(items):
        if cols == 2:
            row = "    (%s, %s)" % (q(r["found"]), q(target))
        else:
            row = "    (%s)" % q(r["found"])
        out.append(row + ("," if i < len(items) - 1 else ""))
    return out


def insert_readings(items, what):
    if not items:
        return
    w("-- %s: %d spellings, %d citations." % (what, len(items), total(items)))
    w("-- A spelling that is some reporter's standard spelling belongs to that")
    w("-- reporter (issue #289) and is not seeded as another's.")
    w("INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk)")
    w("SELECT v.reporter_found, v.reporter_standard, false")
    w("FROM (VALUES")
    sql.extend(values(items, 2))
    w(") AS v(reporter_found, reporter_standard)")
    w("WHERE NOT EXISTS (")
    w("    SELECT 1 FROM legalhist.reporters r")
    w("    WHERE r.reporter_standard = v.reporter_found AND r.reporter_standard <> v.reporter_standard")
    w(")")
    w("ON CONFLICT (reporter_found) DO NOTHING;")
    w("")


LISTED_FLOOR = 100


def update_readings(items, what):
    if not items:
        return
    w("-- %s: %d spellings, %d citations." % (what, len(items), total(items)))
    shown = [d for d in items if d[0]["count"] >= LISTED_FLOOR]
    w("-- Someone called each of these junk, so those with %d citations or more are" % LISTED_FLOOR)
    w("-- listed, commonest first; the other %d follow in the statement." % (len(items) - len(shown)))
    for r, decision, target, why in shown:
        note = why if decision == "statute" or why == "by hand" and not r["agrees"] and not r["hits"] else \
            "%s; name agrees %d, differs %d; first pages %d against %d by chance" % (why, r["agrees"], r["differs"], r["hits"], r["chance"])
        w("--   %-16s -> %-14s %7d citations  (%s)" % ('"%s"' % clean(r["found"]), target, r["count"], note))
    w("UPDATE legalhist.whitelist AS w")
    w("SET junk = false, reporter_standard = v.reporter_standard, junk_kind = NULL")
    w("FROM (VALUES")
    sql.extend(values(items, 2))
    w(") AS v(reporter_found, reporter_standard)")
    w("WHERE w.reporter_found = v.reporter_found AND w.junk;")
    w("")


insert_readings(ins_rep, "Spellings read as reporters")
update_readings(upd_rep, "Spellings the whitelist called junk that are reporters")
insert_readings(ins_stat, "Spellings read as statutes")
update_readings(upd_stat, "Spellings the whitelist called junk that are statutes")
if ins_junk:
    w("-- Spellings that are not reports: %d spellings, %d citations." % (len(ins_junk), total(ins_junk)))
    w("INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk, junk_kind)")
    w("SELECT v.reporter_found, NULL, true, v.junk_kind")
    w("FROM (VALUES")
    sql.extend(values(ins_junk, 2))
    w(") AS v(reporter_found, junk_kind)")
    w("WHERE NOT EXISTS (SELECT 1 FROM legalhist.reporters r WHERE r.reporter_standard = v.reporter_found)")
    w("ON CONFLICT (reporter_found) DO NOTHING;")
    w("")
if upd_kind:
    w("-- Spellings the whitelist already called junk, and what kind each is: %d" % len(upd_kind))
    w("-- spellings, %d citations. A kind someone has set is not overwritten." % total(upd_kind))
    w("UPDATE legalhist.whitelist AS w")
    w("SET junk_kind = v.junk_kind")
    w("FROM (VALUES")
    sql.extend(values(upd_kind, 2))
    w(") AS v(reporter_found, junk_kind)")
    w("WHERE w.reporter_found = v.reporter_found AND w.junk AND w.junk_kind IS NULL;")
    w("")

w("-- migrate:down")
w("SET ROLE = law_admin;")
w("")
w("-- Take out the rows this migration added, each only while it still reads as")
w("-- it was seeded, call junk again the rows it took out of junk, and clear the")
w("-- kinds it set.")


def delete_readings(items):
    if not items:
        return
    w("DELETE FROM legalhist.whitelist AS w")
    w("USING (VALUES")
    sql.extend(values(items, 2))
    w(") AS v(reporter_found, reporter_standard)")
    w("WHERE w.reporter_found = v.reporter_found AND w.reporter_standard = v.reporter_standard AND NOT w.junk;")
    w("")


def rejunk(items):
    if not items:
        return
    w("UPDATE legalhist.whitelist AS w")
    w("SET junk = true, reporter_standard = NULL, fallback_standard = NULL, fallback_any_miss = false")
    w("FROM (VALUES")
    sql.extend(values(items, 2))
    w(") AS v(reporter_found, reporter_standard)")
    w("WHERE w.reporter_found = v.reporter_found AND w.reporter_standard = v.reporter_standard AND NOT w.junk;")
    w("")


if upd_kind:
    w("UPDATE legalhist.whitelist AS w")
    w("SET junk_kind = NULL")
    w("FROM (VALUES")
    sql.extend(values(upd_kind, 2))
    w(") AS v(reporter_found, junk_kind)")
    w("WHERE w.reporter_found = v.reporter_found AND w.junk AND w.junk_kind = v.junk_kind;")
    w("")
if ins_junk:
    w("DELETE FROM legalhist.whitelist AS w")
    w("USING (VALUES")
    sql.extend(values(ins_junk, 1))
    w(") AS v(reporter_found)")
    w("WHERE w.reporter_found = v.reporter_found AND w.junk;")
    w("")
rejunk(upd_stat)
delete_readings(ins_stat)
rejunk(upd_rep)
delete_readings(ins_rep)

with open(OUT_SQL, "w", encoding="utf-8") as fh:
    fh.write("\n".join(sql).rstrip("\n") + "\n")

# --- the record -----------------------------------------------------------------

UNDECIDED_FLOOR = 200

with open(OUT_TSV, "w", encoding="utf-8") as fh:
    fh.write("# Reporter spellings the linker skipped, and what was made of them (issue #407).\n")
    fh.write("# Written by scripts/build-whitelist-probe-migration.py from the file TestWhitelistProbe wrote\n")
    fh.write("# and db/whitelist-hand-readings.tsv. Only spellings the probe sampled are here: those with 20\n")
    fh.write("# citations or more.\n")
    if source:
        fh.write("# source: %s\n" % source)
    fh.write("#\n")
    fh.write("# decision: reporter, statute or junk as seeded; kind, a spelling already junk and the kind it was\n")
    fh.write("# given; pending, a report legalhist.reporters has no row for; doubted, a hand reading the\n")
    fh.write("# citations contradict; undecided, left as it is (only those with %d citations or more are listed).\n" % UNDECIDED_FLOOR)
    fh.write("# was: unlisted, or junk in the whitelist before this.\n")
    fh.write("# reading: the reporter or statute row, or the kind of junk.\n")
    fh.write("# evidence: of the sample of the spelling's citations read as the reporter named.\n")
    fh.write("decision\tcount\twas\treporter_found\treading\tbasis\tevidence\tnamed\texample\n")

    def line(decision, r, reading, basis):
        fh.write("%s\t%d\t%s\t%s\t%s\t%s\t%s\t%d/%d\t%s\n" % (
            decision, r["count"], "junk" if r["status"] == "junk" else "unlisted", clean(r["found"]), reading, basis,
            evidence(r) if decision in ("reporter", "doubted", "undecided") else "", r["named"], r["sampled"], clean(r["example"])))

    for d in order(decided):
        if not d[0].get("unprobed"):
            line(d[1], d[0], d[2], d[3])
    for r, proposed in sorted(pending, key=lambda x: (x[1], -x[0]["count"])):
        line("pending", r, proposed, "by hand")
    for r, why in sorted(doubted, key=lambda x: -x[0]["count"]):
        line("doubted", r, r["std"], why)
    for r in sorted(left, key=lambda r: -r["count"]):
        if r["count"] >= UNDECIDED_FLOOR:
            line("undecided", r, r["std"], r["section"].lower())
