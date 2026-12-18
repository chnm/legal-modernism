package linker

import (
	"regexp"
	"strings"
	"unicode"
)

// This file compares the case name printed before a citation with the name a
// source records for a case (issue #323). The printed name is what the
// detector read off an OCR'd page (citations_unlinked.case_name, issue #387):
// "Wctherell v. Clerkson", "g(y) Latham v. Rutley", "In re Kahley". The
// recorded name is cap.cases.name_abbreviation or the English Reports' er_name
// and murrell_title: "Wetherell against Clerkson", "Latham and others against
// Rutley and others". Neither is clean, so the comparison is of the parties'
// distinctive words, with the OCR's misreadings allowed for, and its answer is
// one of four grades rather than a score.

// NameMatch grades how well a printed case name agrees with a recorded one.
// The zero value means there was nothing to compare.
type NameMatch int

const (
	// NameUnknown: one of the two names is missing, or holds no word that
	// could identify a party ("Anon.", "Same v. Same").
	NameUnknown NameMatch = iota
	// NameMismatch: both names have identifying words and none agree.
	NameMismatch
	// NamePartial: the printed name has two parties and only one of them is
	// found in the recorded name.
	NamePartial
	// NameSingle: the printed name has one party ("In re Kahley", "Pigot's
	// Case", or a name that lost its other half) and the recorded name has it.
	NameSingle
	// NameFull: both of the printed name's parties are found in the recorded
	// name.
	NameFull
)

// String is the value recorded in citation_links.name_check; "" for
// NameUnknown, which is stored as NULL.
func (m NameMatch) String() string {
	switch m {
	case NameMismatch:
		return "mismatch"
	case NamePartial:
		return "partial"
	case NameSingle:
		return "single"
	case NameFull:
		return "full"
	}
	return ""
}

// parties is a case name reduced to the identifying words of its two sides.
// A one-party name ("In re Kahley") has only a; b is nil.
type parties struct {
	a, b []string
	// formal marks a one-party name that says it is one: "Pigot's Case", "In
	// re Kahley", "Ex parte Wray", "Zeigler's Appeal", or a name with a versus
	// that kept only one comparable side ("Debenham v. Ox"). A bare word or
	// two with no versus ("Coventry", "Michs") is as often the tail of a
	// sentence as a name, so it can support a link but not count against one.
	formal bool
	// inherited marks a printed name the detector took from the citation
	// before this one; set by Tables.printedName.
	inherited bool
}

func (p parties) empty() bool { return len(p.a) == 0 && len(p.b) == 0 }

// grade is the grade a comparison of this printed name is recorded with: a
// mismatch is not held against a link when the name was only inherited from
// the citation before (see UnlinkedCitation.CaseNameSource).
func (p parties) grade(m NameMatch) NameMatch {
	if m == NameMismatch && p.inherited {
		return NameUnknown
	}
	return m
}

// versusWords separate the two parties of a case name. The English Reports
// print "against", "versus" and "vers"; the detector normalizes the treatises'
// spellings to "v."; "ads" and "adsm" (ad sectam) reverse the order, which the
// comparison does not depend on.
var versusWords = map[string]bool{
	"v": true, "vs": true, "versus": true, "vers": true, "against": true,
	"agst": true, "ads": true, "adsm": true,
}

// nameNoise are words that appear in case names without identifying a party:
// forms of action and capacity, corporate and official styles, and what the
// reporters add to a name ("and others", "executors of"). They are dropped
// before comparing. A name made only of these compares as unknown.
var nameNoise = map[string]bool{
	"the": true, "and": true, "of": true, "for": true, "others": true, "other": true,
	"another": true, "anr": true, "als": true, "alios": true, "alias": true, "uxor": true,
	"wife": true, "executor": true, "executors": true, "executrix": true, "exor": true,
	"exors": true, "administrator": true, "administrators": true, "administratrix": true,
	"admr": true, "assignee": true, "assignees": true, "trustee": true, "trustees": true,
	"demise": true, "dem": true, "lessee": true, "parte": true, "matter": true,
	"case": true, "cases": true, "esq": true, "esquire": true, "bart": true, "knt": true,
	"sir": true, "lord": true, "lady": true, "company": true, "corporation": true,
	"corp": true, "inc": true, "ltd": true, "limited": true, "appellant": true,
	"appellants": true, "respondent": true, "respondents": true, "plaintiff": true,
	"plaintiffs": true, "defendant": true, "defendants": true, "error": true,
	"same": true, "anon": true, "anonymous": true, "gent": true, "clerk": true,
	"widow": true, "infant": true, "infants": true, "qui": true, "tam": true,
	"rel": true, "relator": true, "use": true, "heirs": true, "estate": true,
	"trusts": true, "trust": true, "will": true, "settlement": true, "petition": true,
	"appeal": true, "application": true, "claim": true, "son": true, "sons": true,
	"jun": true, "junior": true, "sen": true, "senior": true, "younger": true,
	"elder": true, "one": true, "two": true, "sheriff": true, "bankrupt": true,
	"bankrupts": true, "deceased": true, "from": true, "with": true, "his": true,
	"her": true, "their": true, "that": true, "this": true, "see": true, "per": true,
}

// weakWords are words a party's name may consist of without identifying the
// party: the kinds of corporation and public body. A treatise prints "Railway
// Co. v. Tomlinson" for what the report calls "Southwestern Telegraph &
// Telephone Co. v. Andrews" or "Missouri, K. & T. Ry. Co. v. Tomlinson"
// alike, so such a word agreeing is support for a link, but it failing to
// agree is not evidence against one: only proper words are.
var weakWords = map[string]bool{
	"railway": true, "railroad": true, "bank": true, "insurance": true, "assurance": true,
	"telegraph": true, "telephone": true, "city": true, "county": true, "town": true,
	"township": true, "village": true, "borough": true, "board": true, "commissioners": true,
	"commissioner": true, "supervisors": true, "association": true, "society": true,
	"church": true, "school": true, "district": true, "mayor": true, "inhabitants": true,
	"manufacturing": true, "mining": true, "coal": true, "iron": true, "lumber": true,
	"canal": true, "bridge": true, "turnpike": true, "navigation": true, "national": true,
	"mutual": true, "life": true, "fire": true, "savings": true, "building": true,
	"land": true, "express": true, "transportation": true, "electric": true, "street": true,
	"union": true, "president": true, "directors": true, "overseers": true, "selectmen": true,
	"treasurer": true, "collector": true, "auditor": true, "governor": true, "attorney": true,
	"general": true, "bishop": true, "earl": true, "duke": true, "countess": true, "marquis": true,
}

// formalWords mark a one-party name as a name: see parties.formal.
var formalWords = map[string]bool{
	"case": true, "re": true, "parte": true, "matter": true, "appeal": true,
	"estate": true, "trusts": true, "petition": true, "goods": true,
}

// nameClasses fold the styles of a party that the two names spell differently
// into one word, so that "R. v. Cooke", "Rex v. Cooke" and "The King against
// Cooke" have the same first party. A side that is only a class word still
// counts as a party: it tells "Rex v. Smith" from "Smith v. Jones".
var nameClasses = map[string]string{
	"rex": "#crown", "regina": "#crown", "reg": "#crown", "king": "#crown",
	"queen": "#crown", "dominus": "#crown", "crown": "#crown",
	"state": "#state", "commonwealth": "#state", "com": "#state", "comm": "#state",
	"people": "#state", "territory": "#state",
}

// A regnal date in Latin: the reign, and the year or the word for it.
var (
	regnalReign = regexp.MustCompile(`(?i)\b(henrici|edwardi|elizabeth|eliz\b|mari[æa]|ph\.? ?& ?mar\b|philippi|jacobi|caroli|ricardi)`)
	regnalYear  = regexp.MustCompile(`(?i)\b(anno|annis|primo|secundo|tertio|quarto|quinto|sexto|septimo|octavo|nono|decimo|undecimo|duodecimo|vicesimo|tricesimo|quadragesimo)\b`)
	versusIn    = regexp.MustCompile(`(?i)\b(v|vs|versus|vers|against|agst|ads|adsm)\b`)
)

// termHeading reports whether a record's name is the heading of a law term
// and not the name of a case: "Pasch quarto & quinto Ph & Mar", "Hill Anno
// tertio Elizabethæ" (issue #459). The early reports print cases under the
// term they were heard in and give them no names, and the English Reports
// data records the heading as the name, for most of Benloe & Dalison and a
// few cases elsewhere. A heading says nothing about the parties, so it must
// not count against a link as a name that differs would.
func termHeading(name string) bool {
	return regnalReign.MatchString(name) && regnalYear.MatchString(name) && !versusIn.MatchString(name)
}

// parseName reduces a case name to its parties. Words are lower-cased and cut
// at anything that is not a letter, so "Wctherell v. Clerkson," yields
// [wctherell] and [clerkson]; a possessive loses its "s"; words under three
// letters are initials or OCR debris and are dropped, except a lone "r" or
// "u s" on a side, which are the Crown and the United States.
//
// A name with a digit in it is no name. The detector's backward scan
// sometimes takes the citation before for one ("Ld. Ray. 63. (1)", "Plead.
// 59."), and comparing that with a case's name would count against every
// link.
func parseName(name string) parties {
	if strings.ContainsAny(name, "0123456789") {
		return parties{}
	}
	var sides [][]string
	var cur []string
	formal := false
	flush := func() {
		sides = append(sides, cur)
		cur = nil
	}
	for _, w := range splitWords(name) {
		if versusWords[w] {
			flush()
			continue
		}
		if formalWords[w] {
			formal = true
		}
		cur = append(cur, w)
	}
	flush()

	var p parties
	if len(sides) == 1 {
		p.a = identifying(sides[0])
		p.formal = formal
		return p
	}
	// More than one versus ("Doe v. Roe v. Smith", or "v." read twice by the
	// OCR): the first side against everything after it.
	p.a = identifying(sides[0])
	var rest []string
	for _, s := range sides[1:] {
		rest = append(rest, s...)
	}
	p.b = identifying(rest)
	if len(p.a) == 0 {
		// "v. Hoover": a name that lost its first party is a one-party name.
		p.a, p.b = p.b, nil
	}
	// With one side left ("Debenham v. Ox", whose second party is too short
	// to compare), the versus still says this is a case's name.
	p.formal = len(p.b) == 0
	return p
}

// splitWords lower-cases a name and splits it into runs of letters. An
// apostrophe inside a word is dropped along with a following "s", so
// "Pigot's" is "pigot" and "M'Namara" is "mnamara".
func splitWords(name string) []string {
	var out []string
	var b strings.Builder
	end := func() {
		if b.Len() > 0 {
			out = append(out, b.String())
			b.Reset()
		}
	}
	runes := []rune(strings.ToLower(name))
	for i := 0; i < len(runes); i++ {
		r := runes[i]
		switch {
		case unicode.IsLetter(r):
			b.WriteRune(r)
		case r == '\'' || r == '’':
			// A possessive: drop the s and end the word. Any other apostrophe
			// is inside a name (M'Namara, O'Connell) and is simply skipped.
			if i+1 < len(runes) && runes[i+1] == 's' && (i+2 == len(runes) || !unicode.IsLetter(runes[i+2])) {
				i++
				end()
			}
		default:
			end()
		}
	}
	end()
	return out
}

// identifying keeps the words of one side that can identify a party.
func identifying(words []string) []string {
	var out []string
	// "R." alone, or "U. S.", stands for the Crown or the United States.
	joined := strings.Join(words, " ")
	switch joined {
	case "r", "the r":
		return []string{"#crown"}
	case "u s", "us", "united states", "the united states", "united states of america":
		return []string{"#us"}
	}
	for _, w := range words {
		if c, ok := nameClasses[w]; ok {
			out = append(out, c)
			continue
		}
		if len(w) < 3 || nameNoise[w] {
			continue
		}
		out = append(out, w)
	}
	return out
}

// compareNames grades the printed name against a recorded one.
//
// A printed party is found when one of its words agrees with a word anywhere
// in the recorded name, not only on the same side: proceedings in error and
// the English Reports' own titles reverse the parties ("Selby v. Bardons" is
// "Bardons v Selby"). Two printed parties must be found in two different
// recorded words, so that "Smith v. Smith" is not satisfied by one Smith.
func compareNames(printed, recorded parties) NameMatch {
	if printed.empty() || recorded.empty() {
		return NameUnknown
	}
	all := append(append([]string{}, recorded.a...), recorded.b...)

	if len(printed.b) == 0 {
		// One printed party. A class word alone ("Rex") identifies nothing.
		if !hasProper(printed.a) {
			return NameUnknown
		}
		if _, ok := findWord(printed.a, all, -1); ok {
			return NameSingle
		}
		// Only a name that says it is one counts against the link, and not
		// one the OCR may only have garbled.
		if !printed.formal || faint(printed.a, all) {
			return NameUnknown
		}
		return NameMismatch
	}

	// A name with no proper word on either side ("United States v. Railway
	// Co.") can agree with a recorded name but cannot disagree with one.
	nameable := hasProper(printed.a) || hasProper(printed.b)
	ia, okA := findWord(printed.a, all, -1)
	ib, okB := findWord(printed.b, all, -1)
	if okA && okB && ia == ib {
		// Both sides landed on the same recorded word; look for another for
		// either side.
		if _, ok := findWord(printed.b, all, ia); !ok {
			if _, ok := findWord(printed.a, all, ib); !ok {
				okB = false
			}
		}
	}
	switch {
	case okA && okB:
		// "Rex v. State" is not a pair of names: at least one side must have
		// agreed on a proper word.
		if !hasProper(printed.a) && !hasProper(printed.b) {
			return NameUnknown
		}
		return NameFull
	case okA || okB:
		// The side that agreed must be a proper word, or the agreement is
		// only that both cases are prosecutions.
		side := printed.a
		if okB {
			side = printed.b
		}
		if hasProper(side) {
			return NamePartial
		}
		// The other side is the one that has to carry the disagreement.
		other := printed.b
		if okB {
			other = printed.a
		}
		if !hasProper(other) {
			return NameUnknown
		}
	}
	// Nothing agreed. Before calling it a mismatch, allow for a name the OCR
	// has garbled past what sameWord forgives: "Sipars v. Sndl" is Spears v.
	// Snell, and "ol)lInsonI v. Ilurley" Robinson v. Hurley. If any printed
	// word still shares most of its letters, in order, with a recorded word,
	// the names may well be the same, and the comparison says nothing.
	if !nameable || faint(printed.a, all) || faint(printed.b, all) {
		return NameUnknown
	}
	return NameMismatch
}

// faintShare is how much of the longer of two words their longest common
// subsequence must cover for the words to count as faintly alike.
const faintShare = 0.6

// faint reports whether any word of a printed side is faintly like a
// recorded word: five letters or more each, and a longest common subsequence
// covering faintShare of the longer. Four-letter words are left out: three
// letters of four in order is what Hall and Hill share.
func faint(side, recorded []string) bool {
	for _, w := range side {
		if len(w) < 5 || strings.HasPrefix(w, "#") {
			continue
		}
		for _, r := range recorded {
			if len(r) < 5 || strings.HasPrefix(r, "#") {
				continue
			}
			long := len(w)
			if len(r) > long {
				long = len(r)
			}
			if float64(lcs(w, r)) >= faintShare*float64(long) {
				return true
			}
		}
	}
	return false
}

// lcs is the length of the longest common subsequence of a and b.
func lcs(a, b string) int {
	prev := make([]int, len(b)+1)
	cur := make([]int, len(b)+1)
	for i := 1; i <= len(a); i++ {
		for j := 1; j <= len(b); j++ {
			switch {
			case a[i-1] == b[j-1]:
				cur[j] = prev[j-1] + 1
			case prev[j] >= cur[j-1]:
				cur[j] = prev[j]
			default:
				cur[j] = cur[j-1]
			}
		}
		prev, cur = cur, prev
	}
	return prev[len(b)]
}

// hasProper reports whether a side holds a proper word: one that is neither
// a class word nor a weak one.
func hasProper(side []string) bool {
	for _, w := range side {
		if proper(w) {
			return true
		}
	}
	return false
}

func proper(w string) bool { return !strings.HasPrefix(w, "#") && !weakWords[w] }

// findWord returns the index in recorded of the first word that agrees with
// any of the words of a printed side, skipping the index given.
func findWord(side, recorded []string, skip int) (int, bool) {
	for _, w := range side {
		for i, r := range recorded {
			if i != skip && sameWord(w, r) {
				return i, true
			}
		}
	}
	return -1, false
}

// sameWord reports whether two words are the same name as the OCR, the
// printer or the reporter may have spelled it. Class words must be equal.
// Otherwise the words are the same when:
//
//   - they are equal once a final "e" or "s" is dropped: Cook and Cooke,
//     Clark and Clarke, Steven and Stevens;
//   - one begins the other, three letters or more: a treatise abbreviates
//     what the report spells out ("Ins. Co." for Insurance Co., "Manuf." for
//     Manufacturing);
//   - they differ by few enough edits for their length: none under four
//     letters; at four, one letter more or fewer (Edie and Eddie), or one
//     letter the OCR commonly takes for another ("Iunt" for Hunt, but not
//     Hall for Hill); one edit at five and six letters; two from seven. The OCR's commonest two-for-one readings (rn
//     for m, li for h, cl for d, vv for w) count as no edit at all.
func sameWord(a, b string) bool {
	if a == b {
		return true
	}
	if strings.HasPrefix(a, "#") || strings.HasPrefix(b, "#") {
		return false
	}
	if trimFinal(a) == trimFinal(b) {
		return true
	}
	short, long := a, b
	if len(b) < len(a) {
		short, long = b, a
	}
	if len(short) < 3 {
		return false
	}
	if strings.HasPrefix(long, short) {
		return true
	}
	var budget int
	switch n := len(short); {
	case n < 4:
		return false
	case n == 4:
		if len(long) == 5 {
			// One letter more or fewer: Edie and Eddie, Mier and Meier.
			return editDistance(short, long, 1) == 1
		}
		return len(long) == 4 && oneConfusion(short, long)
	case n < 7:
		budget = 1
	default:
		budget = 2
	}
	if len(long)-len(short) > budget+1 {
		return false
	}
	a, b = foldOCR(a), foldOCR(b)
	if a == b {
		return true
	}
	return editDistance(a, b, budget) <= budget
}

// trimFinal drops one final "e" or "s" from a word of five letters or more.
func trimFinal(w string) string {
	if n := len(w); n >= 5 && (w[n-1] == 'e' || w[n-1] == 's') {
		return w[:n-1]
	}
	return w
}

// ocrPairs are the letters the OCR takes for one another often enough that a
// four-letter word differing by one of them is the same word.
var ocrPairs = map[[2]byte]bool{}

func init() {
	for _, p := range []string{"ce", "eo", "co", "il", "lt", "it", "hb", "hk", "hi", "hl", "hn", "un", "nm", "fs", "vy", "rn", "ft", "gq", "ao", "bl", "ii"} {
		ocrPairs[[2]byte{p[0], p[1]}] = true
		ocrPairs[[2]byte{p[1], p[0]}] = true
	}
}

// oneConfusion reports whether two words of the same length differ in exactly
// one letter, and those two letters are ones the OCR confuses.
func oneConfusion(a, b string) bool {
	diff := -1
	for i := 0; i < len(a); i++ {
		if a[i] != b[i] {
			if diff >= 0 {
				return false
			}
			diff = i
		}
	}
	return diff >= 0 && ocrPairs[[2]byte{a[diff], b[diff]}]
}

// foldOCR rewrites the letter pairs the OCR writes for one letter as that
// letter, so the two readings compare equal: "rn" and "m", "li" and "h", "cl"
// and "d", "vv" and "w". Applied to both words, it is a canonical form rather
// than a correction.
var ocrFolds = strings.NewReplacer("rn", "m", "li", "h", "cl", "d", "vv", "w", "ii", "n")

func foldOCR(s string) string { return ocrFolds.Replace(s) }

// editDistance is the Levenshtein distance between a and b, with an adjacent
// transposition as one edit. It gives up and returns max+1 once the distance
// must exceed max.
func editDistance(a, b string, max int) int {
	la, lb := len(a), len(b)
	if la-lb > max || lb-la > max {
		return max + 1
	}
	prev2 := make([]int, lb+1)
	prev := make([]int, lb+1)
	cur := make([]int, lb+1)
	for j := 0; j <= lb; j++ {
		prev[j] = j
	}
	for i := 1; i <= la; i++ {
		cur[0] = i
		best := cur[0]
		for j := 1; j <= lb; j++ {
			cost := 1
			if a[i-1] == b[j-1] {
				cost = 0
			}
			v := prev[j-1] + cost
			if d := prev[j] + 1; d < v {
				v = d
			}
			if d := cur[j-1] + 1; d < v {
				v = d
			}
			if i > 1 && j > 1 && a[i-1] == b[j-2] && a[i-2] == b[j-1] {
				if d := prev2[j-2] + 1; d < v {
					v = d
				}
			}
			cur[j] = v
			if v < best {
				best = v
			}
		}
		if best > max {
			return max + 1
		}
		prev2, prev, cur = prev, cur, prev2
	}
	return prev[lb]
}
