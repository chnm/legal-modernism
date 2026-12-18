package linker

import (
	"regexp"
	"sort"
	"strings"
	"unicode"

	"github.com/lmullen/legal-modernism/go/citations"
)

// This file reads a reporter spelling that legalhist.whitelist does not list
// (issue #407). The whitelist is matched exactly, and it holds 17,000
// spellings, but the treatises print and the OCR renders far more: 4.4 million
// distinct spellings of 11.4 million citations were skipped as not
// whitelisted in the run of 2026-11. Most of that is prose, but a real share
// is a listed spelling with something added or left off:
//
//	"Kans" for "Kans.", "W, R." for "W. R.", "Cromp.& J." for "Cromp. & J."
//	"East. Rep." and "Saund. R." for "East." and "Saund."
//	"M. & W. at p." and "App. Cas. p." for a pin cite
//	"App. Div. (N. Y.)" and "Allen,(Mass.)" for "App. Div." and "Allen"
//
// A spelling the whitelist lacks is reduced by those four rules, in that
// order, and read as the listed spelling it reduces to. Nothing is guessed:
// each rule only removes what carries no meaning, and the result must be a
// spelling every whitelist row agrees on.

// spellingIndex is the whitelist keyed by canonical spelling.
type spellingIndex struct {
	canon map[string]*citations.WhitelistEntry
}

// minCanonLetters is the fewest letters a canonical spelling may have. A
// one-letter spelling is too many reporters at once ("D." is Dunlop, Dallas
// and Denio; "C." Cowen and California) for a spelling the whitelist leaves
// out to be read as the one it lists. Two letters are the commonest reporters
// there are ("N. Y.", "Q. B.", "M. & W."), and rows that disagree about one
// already resolve nothing.
const minCanonLetters = 2

// canonSpelling reduces a spelling to what distinguishes it: spaces, periods,
// commas and apostrophes go, "M'" becomes "Mc", and a parenthesis with no
// partner is dropped ("(Q B.", "Camp)."). Case is kept, since "ch." is a
// chapter and "Ch." Chancery, and so is a balanced parenthetical, since "Sim.
// (N. S.)" is another reporter than "Sim.".
func canonSpelling(s string) string {
	s = strings.NewReplacer("M'", "Mc", "M’", "Mc", "M‘", "Mc").Replace(s)
	var b strings.Builder
	for _, r := range s {
		switch {
		case unicode.IsSpace(r), r == '.', r == ',', r == '\'', r == '’', r == '‘', r == '`':
		default:
			b.WriteRune(r)
		}
	}
	out := b.String()
	if strings.Contains(out, "(") != strings.Contains(out, ")") {
		out = strings.NewReplacer("(", "", ")", "").Replace(out)
	}
	return out
}

func letters(s string) int {
	n := 0
	for _, r := range s {
		if unicode.IsLetter(r) {
			n++
		}
	}
	return n
}

// newSpellingIndex keys the whitelist by canonical spelling. A canonical
// spelling is kept only when every row that reduces to it says the same
// thing: the same reporter and fallback, or junk. "Sim. N. S." is junk in the
// whitelist and "Sim N S" would be Simons's New Series; where rows disagree
// like that, the canonical spelling resolves nothing.
func newSpellingIndex(whitelist map[string]*citations.WhitelistEntry) *spellingIndex {
	ix := &spellingIndex{canon: make(map[string]*citations.WhitelistEntry)}
	conflict := make(map[string]bool)
	// In order of spelling, so that which of several agreeing rows is kept
	// does not depend on map order.
	found := make([]string, 0, len(whitelist))
	for f := range whitelist {
		found = append(found, f)
	}
	sort.Strings(found)
	for _, f := range found {
		e := whitelist[f]
		key := canonSpelling(f)
		if letters(key) < minCanonLetters {
			continue
		}
		if prev, ok := ix.canon[key]; ok {
			if !sameReading(prev, e) {
				conflict[key] = true
			} else if len(e.StateReadings) > len(prev.StateReadings) {
				// The rows agree on what the spelling is. What it means in
				// one state is recorded on the row that was probed ("Pick."
				// and not "Pick"), and holds for the canonical spelling.
				ix.canon[key] = e
			}
			continue
		}
		ix.canon[key] = e
	}
	for key := range conflict {
		delete(ix.canon, key)
	}
	return ix
}

// sameReading reports whether two whitelist rows read a spelling the same way.
func sameReading(a, b *citations.WhitelistEntry) bool {
	if a.Junk != b.Junk || a.Statute != b.Statute || a.FallbackAnyMiss != b.FallbackAnyMiss {
		return false
	}
	if !sameStandard(a.ReporterStandard, b.ReporterStandard) {
		return false
	}
	if (a.Fallback == nil) != (b.Fallback == nil) {
		return false
	}
	return a.Fallback == nil || sameStandard(a.Fallback.ReporterStandard, b.Fallback.ReporterStandard)
}

func sameStandard(a, b *string) bool {
	if a == nil || b == nil {
		return a == b
	}
	return *a == *b
}

var (
	// A trailing "R." or "Rep.": "Saund. R.", "East. Rep.", "Wend. Reports".
	reTrailingReports = regexp.MustCompile(`[\s.,]+(?:R|Rep|Reps|Rept|Repts|Reports)\.?,?$`)
	// What marks the number after it as a page within the case: "M. & W. at
	// p.", "App. Cas. p.", "Q. B. D. at pp.".
	// Missouri's "l. c." and "loc. cit." (loco citato) say the same of a
	// case cited earlier in the opinion: "223 Mo. l. c. 501" (issue #522).
	reTrailingPin = regexp.MustCompile(`[\s.,]+(?:at|(?:(?:at|on|and)[\s,]+)?(?:p|pp|page|pages)|l\. ?c|loc\. ?cit)\.?,?$`)
	// A parenthetical, closed or cut short by the OCR: "(N. Y.)", "(Mass.(".
	reParenthetical = regexp.MustCompile(`\s*,?\s*\(([^()]*)[)(]?\s*,?`)
)

// resolve reads a spelling the whitelist does not list, or reports that it
// cannot. The rules are tried from the least change to the most, and the
// first to reach a canonical spelling decides.
func (ix *spellingIndex) resolve(abbr string) (*citations.WhitelistEntry, bool) {
	if e, ok := ix.lookup(abbr); ok {
		return e, true
	}
	if loc := reTrailingReports.FindStringIndex(abbr); loc != nil {
		if e, ok := ix.lookup(abbr[:loc[0]]); ok {
			return e, true
		}
	}
	if loc := reTrailingPin.FindStringIndex(abbr); loc != nil {
		if e, ok := ix.lookup(abbr[:loc[0]]); ok {
			return e, true
		}
	}
	// A place in parentheses says which reporter of the name is meant, and is
	// dropped only when it is the place of the reporter the rest names:
	// "Allen,(Mass.)" is Allen's Massachusetts Reports, and "App. Cas. (D.
	// C.)" is not the English Appeal Cases.
	if m := reParenthetical.FindStringSubmatchIndex(abbr); m != nil {
		place := placeCode(abbr[m[2]:m[3]])
		rest := strings.TrimSpace(abbr[:m[0]] + " " + abbr[m[1]:])
		if place != "" {
			for _, cand := range []string{rest, reTrailingReports.ReplaceAllString(rest, "")} {
				if e, ok := ix.lookup(cand); ok && !e.Junk && inPlace(e.Jurisdiction, place) {
					return e, true
				}
			}
		}
	}
	return nil, false
}

// pinMarked reports whether a reporter spelling says in words that the page
// after it is a page within the case, not the page the case begins on: "Mo.
// l. c.", "N. Y., at page", "App. Cas. p.".
func pinMarked(abbr string) bool {
	return reTrailingPin.MatchString(abbr)
}

func (ix *spellingIndex) lookup(s string) (*citations.WhitelistEntry, bool) {
	e, ok := ix.canon[canonSpelling(s)]
	return e, ok
}

// inPlace reports whether a reporter's jurisdiction code is of the place a
// parenthetical names: the same state, or the United Kingdom.
func inPlace(jurisdiction, place string) bool {
	if place == "uk" {
		return strings.HasPrefix(jurisdiction, "uk")
	}
	return jurisdiction == place
}

// placeCode turns what a parenthetical says into a jurisdiction code of
// legalhist.reporters.jurisdiction, or "" when it names no place: "N. Y." is
// "us:ny", "Eng." is "uk". A series ("N. S.") or a court ("C. A.") is not a
// place and is never dropped.
func placeCode(s string) string {
	var b strings.Builder
	for _, r := range strings.ToLower(s) {
		if unicode.IsLetter(r) {
			b.WriteRune(r)
		}
	}
	return places[b.String()]
}

// places are the ways the treatises abbreviate a state in a parenthetical.
var places = map[string]string{
	"ala": "us:al", "alabama": "us:al", "ark": "us:ar", "ariz": "us:az", "cal": "us:ca", "calif": "us:ca",
	"colo": "us:co", "col": "us:co", "conn": "us:ct", "del": "us:de", "dc": "us:dc", "fla": "us:fl",
	"ga": "us:ga", "idaho": "us:id", "ill": "us:il", "ind": "us:in", "iowa": "us:ia", "ia": "us:ia",
	"kan": "us:ks", "kans": "us:ks", "ky": "us:ky", "la": "us:la", "me": "us:me", "maine": "us:me",
	"md": "us:md", "mass": "us:ma", "mich": "us:mi", "minn": "us:mn", "miss": "us:ms", "mo": "us:mo",
	"mont": "us:mt", "neb": "us:ne", "nebr": "us:ne", "nev": "us:nv", "nh": "us:nh", "nj": "us:nj",
	"nm": "us:nm", "ny": "us:ny", "nc": "us:nc", "ncar": "us:nc", "nd": "us:nd", "ohio": "us:oh",
	"okl": "us:ok", "okla": "us:ok", "or": "us:or", "ore": "us:or", "oreg": "us:or", "pa": "us:pa",
	"penn": "us:pa", "penna": "us:pa", "ri": "us:ri", "sc": "us:sc", "scar": "us:sc", "sd": "us:sd",
	"tenn": "us:tn", "tex": "us:tx", "utah": "us:ut", "vt": "us:vt", "va": "us:va", "wash": "us:wa",
	"wva": "us:wv", "wis": "us:wi", "wyo": "us:wy", "us": "us:us",
	"eng": "uk", "england": "uk",
}
