package linker

import (
	"sort"
	"strings"

	"github.com/lmullen/legal-modernism/go/citations"
)

// This file reads a reporter spelling that the whitelist does not list and
// that no rule of spelling.go reduces to one it lists (issue #506).
//
// The OCR does not stop at spellings anyone could list. Of the spellings the
// linker skipped in the run of 2026-11, 4.3 million occur fewer than twenty
// times each, 6.5 million citations between them: "Kmn." for "Kan.",
// "Huumph." for "Humph.", "De G. Ms. & G." for "De G. M. & G.". A spelling
// seen once cannot be judged as a spelling. But a citation can carry its own
// evidence:
//
//	Thompson v. Smith, 91 Kmn. 9
//
// "Kan." is one letter from "Kmn.", a case begins at 91 Kan. 9, and it is
// Thompson v. Smith. The volume, the page and both parties agree, which
// chance does not arrange. So the citation is linked. It is linked only then:
// the reporters tried are those the spelling is near, the case must begin on
// the cited page, its recorded name must agree with the printed one in both
// parties, and if two reporters fit, neither is taken.

// maxNearCandidates bounds the reporters tried for one spelling. A spelling
// near more than this many is too short or too common to mean any of them.
const maxNearCandidates = 16

// nearIndex finds the reporters a spelling is near.
type nearIndex struct {
	// entries holds a plain whitelist entry for each reporter, one with no
	// second reading, to link a citation as that reporter.
	entries map[string]*citations.WhitelistEntry
	// keys are the canonical forms of the listed spellings of reporters, and
	// reporters[i] the reporters whose spellings reduce to keys[i].
	keys      []string
	folds     []string
	reporters [][]string
	// byLower and byFold find the keys that are the same but for case, and
	// the same once the letters the OCR confuses are folded together.
	byLower map[string][]int32
	byFold  map[string][]int32
	// byDeletion finds the keys within an edit or two: it holds each key and
	// what is left of it with one character deleted, and two for the longer
	// ones. Two spellings within an edit of each other share such a remnant.
	byDeletion map[string][]int32
	// titles holds each reporter's title, as words, under the first letter
	// of its first word.
	titles map[byte][]reporterTitle
}

type reporterTitle struct {
	standard string
	words    []string
}

// newNearIndex builds the index from the whitelist and the reporters'
// titles (reporter_standard to reporter_title). Junk and statute rows are
// left out: a spelling near a junk spelling is not thereby junk, and neither
// links anything.
func newNearIndex(whitelist map[string]*citations.WhitelistEntry, titles map[string]string) *nearIndex {
	ix := &nearIndex{
		entries:    make(map[string]*citations.WhitelistEntry),
		byLower:    make(map[string][]int32),
		byFold:     make(map[string][]int32),
		byDeletion: make(map[string][]int32),
		titles:     make(map[byte][]reporterTitle),
	}
	found := make([]string, 0, len(whitelist))
	for f := range whitelist {
		found = append(found, f)
	}
	sort.Strings(found) // so that nothing below depends on map order

	keyOf := make(map[string]int32)
	for _, f := range found {
		e := whitelist[f]
		if e.Junk || e.Statute || e.ReporterStandard == nil {
			continue
		}
		std := *e.ReporterStandard
		// The reporter's own standard spelling, if the whitelist lists it,
		// is the entry to link with; failing that, the first listed.
		if cur, ok := ix.entries[std]; !ok || (f == std && cur != nil) {
			plain := *e
			plain.Fallback = nil
			plain.FallbackAnyMiss = false
			ix.entries[std] = &plain
		}
		for _, form := range spellingForms(f) {
			key := canonSpelling(form)
			if letters(key) < minCanonLetters {
				continue
			}
			i, ok := keyOf[key]
			if !ok {
				i = int32(len(ix.keys))
				keyOf[key] = i
				ix.keys = append(ix.keys, key)
				ix.folds = append(ix.folds, foldSpelling(key))
				ix.reporters = append(ix.reporters, nil)
			}
			if !contains(ix.reporters[i], std) {
				ix.reporters[i] = append(ix.reporters[i], std)
			}
		}
	}
	for i, key := range ix.keys {
		n := int32(i)
		lower := strings.ToLower(key)
		ix.byLower[lower] = append(ix.byLower[lower], n)
		ix.byFold[ix.folds[i]] = append(ix.byFold[ix.folds[i]], n)
		for _, d := range deletions(key) {
			ix.byDeletion[d] = append(ix.byDeletion[d], n)
		}
	}

	standards := make([]string, 0, len(titles))
	for std := range titles {
		standards = append(standards, std)
	}
	sort.Strings(standards)
	for _, std := range standards {
		if ix.entries[std] == nil {
			continue // no listed spelling, so nothing to link with
		}
		words := titleWords(titles[std])
		if len(words) == 0 || words[0] == "" {
			continue
		}
		ix.titles[words[0][0]] = append(ix.titles[words[0][0]], reporterTitle{standard: std, words: words})
	}
	return ix
}

// candidates returns an entry for each reporter the spelling is near: one
// with a listed spelling that is the same but for case, the same once the
// letters the OCR confuses are folded together, or within one edit (two for
// spellings of seven characters or more), and one whose title the spelling
// abbreviates. It is the list worth trying, and decides nothing.
func (ix *nearIndex) candidates(spelling string) []*citations.WhitelistEntry {
	var out []*citations.WhitelistEntry
	var seen map[string]bool
	add := func(std string) {
		if seen[std] || len(out) >= maxNearCandidates {
			return
		}
		if seen == nil {
			seen = make(map[string]bool)
		}
		seen[std] = true
		out = append(out, ix.entries[std])
	}
	for _, form := range spellingForms(spelling) {
		key := canonSpelling(form)
		if letters(key) < minCanonLetters {
			continue
		}
		fold := foldSpelling(key)
		for _, i := range ix.byLower[strings.ToLower(key)] {
			for _, std := range ix.reporters[i] {
				add(std)
			}
		}
		for _, i := range ix.byFold[fold] {
			for _, std := range ix.reporters[i] {
				add(std)
			}
		}
		for _, d := range deletions(key) {
			for _, i := range ix.byDeletion[d] {
				if nearSpelling(key, fold, ix.keys[i], ix.folds[i]) == "" {
					continue
				}
				for _, std := range ix.reporters[i] {
					add(std)
				}
			}
		}
		if words := spellingWords(form); len(words) > 0 && words[0] != "" {
			for _, t := range ix.titles[words[0][0]] {
				if abbreviates(words, t.words) {
					add(t.standard)
				}
			}
		}
	}
	return out
}

// spellingForms are a spelling as it stands and without a parenthetical or a
// trailing "Rep.": "Johns. Ch. (N. Y.)" is near nothing, and "Johns. Ch." is
// listed.
func spellingForms(spelling string) []string {
	forms := []string{spelling}
	base := strings.TrimSpace(reTrailingReports.ReplaceAllString(reParenthetical.ReplaceAllString(spelling, " "), ""))
	if base != spelling && base != "" {
		forms = append(forms, base)
	}
	return forms
}

// deletions returns a canonical spelling and what is left of it with one
// character deleted, and with two for a spelling of seven characters or
// more, which is as far apart as nearSpelling lets two spellings be. A
// spelling of under three characters has none: it is too short to be one
// edit from anything.
func deletions(key string) []string {
	r := []rune(key)
	if len(r) < 3 {
		return nil
	}
	out := make([]string, 0, 1+len(r))
	out = append(out, key)
	for i := range r {
		out = append(out, string(r[:i])+string(r[i+1:]))
	}
	if len(r) < 7 {
		return out
	}
	for i := range r {
		for j := i + 1; j < len(r); j++ {
			out = append(out, string(r[:i])+string(r[i+1:j])+string(r[j+1:]))
		}
	}
	return out
}

func contains(list []string, s string) bool {
	for _, x := range list {
		if x == s {
			return true
		}
	}
	return false
}

// byNearSpelling links a citation whose spelling nothing reads, when the
// citation itself shows which reporter is meant: under exactly one reporter
// the spelling is near, a case begins on the cited page, and its recorded
// name agrees in both parties with the name printed before the citation. It
// returns nil when that is not so, and the citation is skipped as before.
//
// Only a name the detector read directly before the citation counts. One
// inherited from the citation before, or taken from the row above in a table
// of cases, is a name for some citation, and here the name is the whole of
// the evidence.
func byNearSpelling(c *citations.UnlinkedCitation, t *Tables) *citations.LinkResult {
	if t.near == nil || t.names == nil || c.CaseName == "" || c.CaseNameSource != citations.CaseNameDirect {
		return nil
	}
	var found *citations.LinkResult
	for _, entry := range t.near.candidates(c.ReporterAbbr) {
		r := route(c, entry, t, &citations.LinkResult{CitationID: c.ID})
		if r.NameCheck != NameFull.String() || !exactTier(r.MatchTier) {
			continue
		}
		if r.Status != citations.StatusLinkedCAP && r.Status != citations.StatusLinkedEnglishReports {
			continue
		}
		if found != nil && !sameCase(found, r) {
			return nil // two reporters fit, so the name does not say which
		}
		if found == nil {
			found = r
		}
	}
	if found == nil {
		return nil
	}
	if found.Status == citations.StatusLinkedCAP {
		found.MatchTier = citations.TierCAPNameSpelling
	} else {
		found.MatchTier = citations.TierERNameSpelling
	}
	return found
}

// sameCase reports whether two links are to one case.
func sameCase(a, b *citations.LinkResult) bool {
	if a.CAPCaseID != nil && b.CAPCaseID != nil {
		return *a.CAPCaseID == *b.CAPCaseID
	}
	if a.ERCaseID != nil && b.ERCaseID != nil {
		return *a.ERCaseID == *b.ERCaseID
	}
	return false
}

// foldSpelling reduces a canonical spelling to a skeleton in which the
// letters and digits the OCR takes for one another are the same character.
// It is far too loose to decide anything, and is used only to find the
// reporters worth trying.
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
