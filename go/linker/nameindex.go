package linker

import (
	"sort"
	"strconv"
	"strings"

	"github.com/lmullen/legal-modernism/go/citations"
)

// Names holds the recorded names of the cases a citation can link to, which
// the cascade compares with the case name printed before the citation (issue
// #323). Nil maps hold no names, and every comparison with them is unknown.
type Names struct {
	CAP map[int64]string             // cap.cases.name_abbreviation
	ER  map[string]citations.ERNames // english_reports.cases er_name and murrell_title
	// CAPPages is the number of pages after the first of each CAP case of
	// more than one page, for finding the case a pin cite falls in (issue
	// #522). Nil finds none.
	CAPPages map[int64]int32
	// Rewrite is applied to a recorded name before it is compared, and should
	// be the rewriting the detector applied to the text the printed name was
	// read from: the OCR corrections of legalhist.ocr_corrections. Those are
	// written for reporter abbreviations and applied to the whole page, so
	// they change names too: "Mill" becomes "Mich", and Miller is printed in
	// citations_unlinked.case_name as "Micher" (issue #345). Putting the
	// recorded name through the same rules makes the two agree again. Nil
	// leaves the names as they are.
	Rewrite func(string) string
}

// pagedCase is one case of a volume: the page its cite names and its id.
type pagedCase[K comparable] struct {
	page int
	id   K
}

// nameIndex is what the cascade knows about names: the recorded names, and
// for each source the cases of every reporter volume, so that the case of a
// printed name can be looked for in the volume a citation names. The volumes
// are keyed the way citeIndex keys them, by the volume and reporter that
// splitCite reads off a cite string, and are built from the same maps the
// cascade probes, so a volume a probe can reach is a volume that can be
// searched.
type nameIndex struct {
	capNames map[int64]string
	capPages map[int64]int32
	rewrite  func(string) string
	erNames  map[string]erParsed
	capVols  map[string][]pagedCase[int64]
	erVols   map[string][]pagedCase[string]
	// capReps and erReps list each reporter's volume keys, so that every
	// volume of a reporter can be searched for a case that begins on one page.
	capReps map[string][]string
	erReps  map[string][]string
}

// erParsed is an English Reports case's two names, parsed once at startup:
// there are only 125K of them, and each is compared many times.
type erParsed struct {
	name, title parties
}

// SetNames gives the tables the recorded names and builds the volume indexes.
// Without it the cascade links exactly as it did before names were used.
func (t *Tables) SetNames(n Names) {
	rewrite := n.Rewrite
	if rewrite == nil {
		rewrite = func(s string) string { return s }
	}
	ix := &nameIndex{
		capNames: n.CAP,
		capPages: n.CAPPages,
		rewrite:  rewrite,
		erNames:  make(map[string]erParsed, len(n.ER)),
		capVols:  make(map[string][]pagedCase[int64]),
		erVols:   make(map[string][]pagedCase[string]),
		capReps:  make(map[string][]string),
		erReps:   make(map[string][]string),
	}
	for id, names := range n.ER {
		parsed := erParsed{title: parseName(rewrite(names.Title))}
		if !termHeading(names.Name) {
			parsed.name = parseName(rewrite(names.Name))
		}
		ix.erNames[id] = parsed
	}
	add := func(cite string, id int64) {
		vol, reporter, page, ok := splitCite(cite)
		if !ok {
			return
		}
		key := volumeKey(vol, reporter)
		if _, seen := ix.capVols[key]; !seen {
			ix.capReps[reporter] = append(ix.capReps[reporter], key)
		}
		ix.capVols[key] = append(ix.capVols[key], pagedCase[int64]{page: page, id: id})
	}
	for cite, id := range t.capCites {
		add(cite, id)
	}
	for cite, shared := range t.capShared {
		for _, sc := range shared {
			add(cite, sc.ID)
		}
	}
	for cite, er := range t.erCites {
		vol, reporter, page, ok := splitCite(cite)
		if !ok {
			continue
		}
		key := volumeKey(vol, reporter)
		if _, seen := ix.erVols[key]; !seen {
			ix.erReps[reporter] = append(ix.erReps[reporter], key)
		}
		if er.Ambiguous {
			for _, id := range er.IDs {
				ix.erVols[key] = append(ix.erVols[key], pagedCase[string]{page: page, id: id})
			}
			continue
		}
		ix.erVols[key] = append(ix.erVols[key], pagedCase[string]{page: page, id: er.ID})
	}
	// Map iteration order is random; sort so that a run's choices among equal
	// candidates do not depend on it.
	for _, cases := range ix.capVols {
		sort.Slice(cases, func(i, j int) bool {
			if cases[i].page != cases[j].page {
				return cases[i].page < cases[j].page
			}
			return cases[i].id < cases[j].id
		})
	}
	for _, cases := range ix.erVols {
		sort.Slice(cases, func(i, j int) bool {
			if cases[i].page != cases[j].page {
				return cases[i].page < cases[j].page
			}
			return cases[i].id < cases[j].id
		})
	}
	for _, keys := range ix.capReps {
		sort.Strings(keys)
	}
	for _, keys := range ix.erReps {
		sort.Strings(keys)
	}
	t.names = ix
}

// printedName parses the case name printed before a citation. It is empty
// when the tables hold no names, so that nothing is compared.
func (t *Tables) printedName(c *citations.UnlinkedCitation) parties {
	if t.names == nil || c.CaseName == "" {
		return parties{}
	}
	p := parseName(c.CaseName)
	p.inherited = c.CaseNameSource == citations.CaseNameParallel
	return p
}

// checkCAP grades the printed name against a CAP case's.
func (t *Tables) checkCAP(printed parties, id int64) NameMatch {
	if t.names == nil || printed.empty() {
		return NameUnknown
	}
	name, ok := t.names.capNames[id]
	if !ok {
		return NameUnknown
	}
	return printed.grade(compareNames(printed, parseName(t.names.rewrite(name))))
}

// checkER grades the printed name against an English Reports case's, taking
// the better of its two names: a few records carry another case's name in one
// of them (issue #460).
func (t *Tables) checkER(printed parties, id string) NameMatch {
	if t.names == nil || printed.empty() {
		return NameUnknown
	}
	n, ok := t.names.erNames[id]
	if !ok {
		return NameUnknown
	}
	a, b := compareNames(printed, n.name), compareNames(printed, n.title)
	if b > a {
		a = b
	}
	return printed.grade(a)
}

// agrees reports whether a grade supports a link: every grade but a mismatch.
// An unknown comparison is no evidence against the cite, and one party of two
// agreeing is what the OCR leaves of many names ("added v. Robertson" for
// Brunskill v. Robertson).
func agrees(m NameMatch) bool { return m != NameMismatch }

// named is a case found by its name.
type named[K comparable] struct {
	id    K
	page  int
	match NameMatch
	cite  string // the case's own cite in the volume searched
}

// pickShared chooses, among the cases that share one cite, the one of the
// printed name: the case with the best grade, if no other has it. The cases
// begin on the same page, so even one party of two is enough to tell them
// apart; a mismatch never is.
func pickShared[K comparable](ids []K, grade func(K) NameMatch) (K, NameMatch, bool) {
	var best K
	bestMatch, tie := NameUnknown, false
	for _, id := range ids {
		m := grade(id)
		switch {
		case m > bestMatch:
			best, bestMatch, tie = id, m, false
		case m == bestMatch:
			tie = true
		}
	}
	if tie || bestMatch < NamePartial {
		var zero K
		return zero, NameUnknown, false
	}
	return best, bestMatch, true
}

// byName looks in the volumes named by keys for the case of the printed
// name, for a citation whose page did not settle it. Only a full agreement
// counts: both printed parties found in the recorded name, or for a one-party
// name ("In re Kahley") a recorded name of one party that has it. Elsewhere
// in a volume, one party of two is what any two cases with a common surname
// share.
//
// When several cases of the volume have the name, the one meant is the last
// that begins at or before the cited page: a volume reports "Smith v. Jones"
// twice when the case came back, and the page cited falls in or after one of
// them. If none begins before the page, nothing in the citation says which
// was meant, and none is returned.
func byName[K comparable](printed parties, page int, vols map[string][]pagedCase[K], keys []string, grade func(K) (NameMatch, bool), admit func(K) bool) (named[K], bool) {
	var found []named[K]
	seen := make(map[K]bool)
	for _, key := range keys {
		for _, pc := range vols[key] {
			if seen[pc.id] {
				continue
			}
			m, onePartyRecorded := grade(pc.id)
			full := m == NameFull || (m == NameSingle && len(printed.b) == 0 && onePartyRecorded)
			if !full || !admit(pc.id) {
				continue
			}
			seen[pc.id] = true
			found = append(found, named[K]{id: pc.id, page: pc.page, match: m, cite: joinCite(key, pc.page)})
		}
	}
	switch len(found) {
	case 0:
		return named[K]{}, false
	case 1:
		return found[0], true
	}
	var best named[K]
	ok := false
	for _, f := range found {
		if f.page > page {
			continue
		}
		switch {
		case !ok || f.page > best.page:
			best, ok = f, true
		case f.page == best.page:
			// Two cases of the name begin on the same page.
			return named[K]{}, false
		}
	}
	return best, ok
}

// joinCite rebuilds the cite string of a case from its volume key and page:
// the inverse of splitCite and volumeKey.
func joinCite(key string, page int) string {
	vol, reporter, _ := strings.Cut(key, "\x00")
	if vol == "" {
		return reporter + " " + strconv.Itoa(page)
	}
	return vol + " " + reporter + " " + strconv.Itoa(page)
}

// byNameAtPage looks through every other volume of the reporters the probes
// named for a case of the printed name that begins on the cited page (issue
// #249). A citation whose volume was misprinted or misread -- "54 Conn. 117"
// for 84 Conn. 117, "09 Pa. St. 471" for 69 -- or left out, as the old English
// reports paged straight through their volumes often are ("Cowp. 469"), names
// a page that begins the case in one volume of the reporter and no other. The
// page and both parties must agree, and exactly one case may do so: anything
// less is as likely another case as the one cited.
func byNameAtPage[K comparable](printed parties, page int, vols map[string][]pagedCase[K], reps map[string][]string, probes []string, grade func(K) (NameMatch, bool), admit func(K) bool) (named[K], bool) {
	cited := make(map[string]bool)
	var reporters []string
	seenRep := make(map[string]bool)
	for _, p := range probes {
		vol, reporter, _, ok := splitCite(p)
		if !ok {
			continue
		}
		cited[volumeKey(vol, reporter)] = true
		if !seenRep[reporter] {
			seenRep[reporter] = true
			reporters = append(reporters, reporter)
		}
	}
	var found named[K]
	n := 0
	seen := make(map[K]bool)
	for _, reporter := range reporters {
		for _, key := range reps[reporter] {
			if cited[key] {
				continue // the cited volume was searched by byName
			}
			cases := vols[key]
			i := sort.Search(len(cases), func(i int) bool { return cases[i].page >= page })
			for ; i < len(cases) && cases[i].page == page; i++ {
				id := cases[i].id
				if seen[id] {
					continue
				}
				m, onePartyRecorded := grade(id)
				full := m == NameFull || (m == NameSingle && len(printed.b) == 0 && onePartyRecorded)
				if !full || !admit(id) {
					continue
				}
				seen[id] = true
				found = named[K]{id: id, page: page, match: m, cite: joinCite(key, page)}
				n++
			}
		}
	}
	return found, n == 1
}

// volumeKeys returns the reporter-volume keys of the cite strings probed, in
// order and without repeats.
func volumeKeys(probes []string) []string {
	keys := make([]string, 0, len(probes))
	seen := make(map[string]bool, len(probes))
	for _, p := range probes {
		vol, reporter, _, ok := splitCite(p)
		if !ok {
			continue
		}
		key := volumeKey(vol, reporter)
		if !seen[key] {
			seen[key] = true
			keys = append(keys, key)
		}
	}
	return keys
}

// pagedRunProbes narrows the probes of a citation that names no volume, of
// reports paged straight through their volumes, to the volume its page falls
// in (issue #459). volumeForms tries such a citation under every volume of
// the run, which is right for the cite itself, since only one volume has the
// page. A search of a volume for the printed name is another matter: "Plowd.
// 118" is in the first part, and a case of a like name at page 526 of the
// second is not the case at a misprinted page. The volume is the last one
// whose first case begins at or before the page, or the first volume when
// the page comes before them all.
func (t *Tables) pagedRunProbes(probes []string, page int) []string {
	if t.names == nil {
		return probes
	}
	first := make(map[string]int)
	for _, key := range volumeKeys(probes) {
		cases := t.names.erVols[key]
		if len(cases) == 0 {
			continue
		}
		lo := cases[0].page
		for _, c := range cases {
			if c.page < lo {
				lo = c.page
			}
		}
		first[key] = lo
	}
	if len(first) < 2 {
		return probes
	}
	var in, earliest string
	for key, lo := range first {
		if earliest == "" || lo < first[earliest] {
			earliest = key
		}
		if lo <= page && (in == "" || lo > first[in]) {
			in = key
		}
	}
	if in == "" {
		in = earliest
	}
	kept := make([]string, 0, len(probes))
	for _, p := range probes {
		vol, reporter, _, ok := splitCite(p)
		if !ok {
			continue
		}
		if key := volumeKey(vol, reporter); key == in || len(t.names.erVols[key]) == 0 {
			kept = append(kept, p)
		}
	}
	return kept
}

// capByName looks for the CAP case of the printed name in the volumes the
// probes named. The year gate applies as it does to every hit, but on a copy:
// a case of the name that was decided too late is passed over without being
// reported as an anachronism, since nothing but its name pointed to it.
func (t *Tables) capByName(printed parties, page int, probes []string, gate *yearGate) (named[int64], bool) {
	if t.names == nil || printed.empty() {
		return named[int64]{}, false
	}
	g := *gate
	return byName(printed, page, t.names.capVols, volumeKeys(probes),
		func(id int64) (NameMatch, bool) {
			name, ok := t.names.capNames[id]
			if !ok {
				return NameUnknown, false
			}
			rec := parseName(t.names.rewrite(name))
			return compareNames(printed, rec), len(rec.b) == 0
		},
		func(id int64) bool { return admits(&g, t.years.CAP, id) })
}

// erByName is capByName for the English Reports.
func (t *Tables) erByName(printed parties, page int, probes []string, gate *yearGate) (named[string], bool) {
	if t.names == nil || printed.empty() {
		return named[string]{}, false
	}
	g := *gate
	return byName(printed, page, t.names.erVols, volumeKeys(probes),
		func(id string) (NameMatch, bool) {
			n, ok := t.names.erNames[id]
			if !ok {
				return NameUnknown, false
			}
			a, b := compareNames(printed, n.name), compareNames(printed, n.title)
			one := len(n.title.b) == 0 && len(n.name.b) == 0
			if b > a {
				return b, one
			}
			return a, one
		},
		func(id string) bool { return admits(&g, t.years.ER, id) })
}

// capByNameAtPage looks for the CAP case of the printed name that begins on
// the cited page of another volume of the reporter. See byNameAtPage.
func (t *Tables) capByNameAtPage(printed parties, page int, probes []string, gate *yearGate) (named[int64], bool) {
	if t.names == nil || printed.empty() {
		return named[int64]{}, false
	}
	g := *gate
	return byNameAtPage(printed, page, t.names.capVols, t.names.capReps, probes,
		func(id int64) (NameMatch, bool) {
			name, ok := t.names.capNames[id]
			if !ok {
				return NameUnknown, false
			}
			rec := parseName(t.names.rewrite(name))
			return compareNames(printed, rec), len(rec.b) == 0
		},
		func(id int64) bool { return admits(&g, t.years.CAP, id) })
}

// erByNameAtPage is capByNameAtPage for the English Reports.
func (t *Tables) erByNameAtPage(printed parties, page int, probes []string, gate *yearGate) (named[string], bool) {
	if t.names == nil || printed.empty() {
		return named[string]{}, false
	}
	g := *gate
	return byNameAtPage(printed, page, t.names.erVols, t.names.erReps, probes,
		func(id string) (NameMatch, bool) {
			n, ok := t.names.erNames[id]
			if !ok {
				return NameUnknown, false
			}
			a, b := compareNames(printed, n.name), compareNames(printed, n.title)
			one := len(n.title.b) == 0 && len(n.name.b) == 0
			if b > a {
				return b, one
			}
			return a, one
		},
		func(id string) bool { return admits(&g, t.years.ER, id) })
}

// maxCasePages bounds how far back in a volume capPin looks for the case a
// page falls in. The longest opinions run to a few hundred pages.
const maxCasePages = 1500

// capPin finds the CAP case a pin cite falls in: the case of the cited
// volume that begins before the cited page and has not ended by it (issue
// #522).
//
// The page alone does not say which case is cited. Page-range matching once
// linked every such citation (issues #242 and #243) and was removed, because
// most of its links were wrong (issue #393): a citation that misses is as
// often a misread number or a parallel cite as a pin cite, and every page of
// a volume is inside some case. So something else must say the citation is a
// pin cite into this case, one of two things.
//
// The printed name. When it agrees with the name of the case the page falls
// in, in any degree, that is the case: one party of two is weak evidence
// anywhere in a volume, which is why capByName asks for both, but the case
// that holds the cited page is one case, not a volume of them. Measured on
// the opinions of 31,536 CAP cases, the name of the case before a page that
// it does not hold agreed in 27 of 1,650 citations.
//
// The citation's own words. "223 Mo. l. c. 501" and "144 N. Y., at page 688"
// say that the page is inside the case (pinMarked), so the case that holds
// it is linked with no name, or with one that cannot be compared. A name
// that plainly differs is never linked on.
//
// Exactly one case may hold the page: a memorandum printed in the space a
// longer case leaves begins inside it, and then nothing says which is meant.
// A name inherited from the citation before is not evidence for the first
// rule. The year gate applies on a copy, as in capByName.
func (t *Tables) capPin(printed parties, marked bool, page int, probes []string, gate *yearGate) (named[int64], string, bool) {
	if t.names == nil || t.names.capPages == nil {
		return named[int64]{}, "", false
	}
	if printed.empty() && !marked {
		return named[int64]{}, "", false
	}
	g := *gate
	var holding []named[int64]
	seen := make(map[int64]bool)
	for _, key := range volumeKeys(probes) {
		cases := t.names.capVols[key]
		// The cases that begin before the page, latest first.
		i := sort.Search(len(cases), func(i int) bool { return cases[i].page >= page })
		for i--; i >= 0 && page-cases[i].page <= maxCasePages; i-- {
			pc := cases[i]
			if seen[pc.id] {
				continue
			}
			seen[pc.id] = true
			if extra, ok := t.names.capPages[pc.id]; !ok || pc.page+int(extra) < page {
				continue
			}
			if !admits(&g, t.years.CAP, pc.id) {
				continue
			}
			holding = append(holding, named[int64]{id: pc.id, page: pc.page, match: t.checkCAP(printed, pc.id), cite: joinCite(key, pc.page)})
		}
	}
	if len(holding) != 1 {
		return named[int64]{}, "", false
	}
	n := holding[0]
	switch n.match {
	case NameFull, NameSingle, NamePartial:
		if !printed.inherited {
			return n, citations.TierCAPNamePin, true
		}
	case NameMismatch:
		return named[int64]{}, "", false
	}
	if marked {
		return n, citations.TierCAPPinMarked, true
	}
	return named[int64]{}, "", false
}
