package linker

import "github.com/lmullen/legal-modernism/go/citations"

// A stub case is a case no source holds, known only by its citation: a row of
// legalhist.stub_cases keyed "{volume} {reporter_standard} {page}" (issue
// #248). The cascade makes one itself, last of all, for a citation whose
// reporter is in no source (issue #533): the link and the stub it points at
// are written by the same linker run, so there is no registry to build from a
// first pass's misses and no second pass to link to it.
//
// Three things must hold, and they are what the registry's SQL build used to
// test over the whole ledger after the fact:
//
//   - No source knows the reporter. The failure tier is reporter_absent, which
//     says none of the spellings probed -- the standard one, CAP's, a
//     volume's translation -- is in a source; and on the US route none of the
//     reporter's alternate spellings is either (heldUnderAlternate). A source
//     that holds the reporter and misses the citation has a coverage gap or
//     was handed a pin cite, and a stub there would mint a second record of a
//     case the source may hold.
//   - The volume is one the probes could be trusted with: not a volume of a
//     reporter CAP renumbers that reporters_diffvols has no row for, which is
//     a gap in that table and not a reporter no one holds.
//   - The citation identifies a case: it has a page, and a volume or, for a
//     reporter cited by year, the year (stubFor).
//
// Nothing here counts how often the string is cited, which no one citation
// can know. A stub is still a string the corpora cite five times or more
// (db/queries/stub-case-threshold.sql is how five was sized), and that is
// applied afterwards: the link made here is provisional, it records the stub
// as its stub_candidate, and make db-stubs (db/stub_cases.sql), once both
// corpora are linked, counts each candidate's citations and sends the links
// to a stub cited fewer than five times back to no_match at reporter_absent.
// The registry row stays, so the registry holds more strings than are linked
// to, most of them cited once or twice.

// stubIndex is the set of cite strings of the stubs someone identified, those
// with a row in legalhist.stub_case_metadata (Tables.namedStubs). They are
// the one part of the registry the cascade reads, because one of them can
// stand in for a case missing from a reporter a source does hold, where the
// cascade would never make a stub (fillsGap, issue #459). Keys take the form
// buildStandardCite builds.
//
// A nil index is valid and never matches.
type stubIndex map[string]struct{}

// lookup reports the first of the given standard-form cite strings that names a
// stub. The forms are the ones volumeForms produced, most faithful first, so on
// a single-volume reporter a citation detected as "Toth 123" reaches the stub
// keyed "1 Toth 123" through its variant, the same way it reaches CAP.
func (ix stubIndex) lookup(forms []string) (string, bool) {
	for _, f := range forms {
		if _, ok := ix[f]; ok {
			return f, true
		}
	}
	return "", false
}

// fillsGap reports whether a miss at this tier, in a reporter a source holds,
// may be a case the source lacks: the reporter was found and no case begins
// at the cited page, or the cited volume is not there. It is not so when
// several cases share the cite, or one was found and refused, since then the
// source does hold something at the page.
func fillsGap(tier string) bool {
	switch tier {
	case citations.TierUSPageAbsent, citations.TierUSVolumeAbsent,
		citations.TierUKPageAbsent, citations.TierUKVolumeAbsent:
		return true
	}
	return false
}

// stubFor returns the stub case a citation names under a reading of its
// spelling, and false when the citation does not identify a case.
//
// It needs a page, and a volume. For a single-volume reporter the volume-less
// form and the volume-1 form are one cite, written as volume 1, the
// equivalence volumeForms applies when it probes. A reporter cited by year is
// keyed by the year too, when the citation carries one from the reporter's
// cited_by_year_from on, "[1905] 2 K.B. 1", because the volume restarts every
// year; such a citation may have no volume at all, "[1893] L.R.A.C. 22". A
// volume-less citation of any other reporter names no case.
//
// The key is the string buildStandardCite builds for the same volume, so a
// stub is reached under exactly the cite the cascade probes and records as
// cite_cleaned.
func stubFor(c *citations.UnlinkedCitation, entry *citations.WhitelistEntry) (*citations.StubCase, bool) {
	if c.Page <= 0 {
		return nil, false
	}
	keyed := *c
	if keyed.Volume == nil && entry.SingleVol {
		one := 1
		keyed.Volume = &one
	}
	stub := &citations.StubCase{ReporterStandard: *entry.ReporterStandard, Page: c.Page}
	if yearPrefix(c, entry) != "" {
		year := *c.Year
		stub.VolYear = &year
	}
	switch {
	case keyed.Volume != nil && *keyed.Volume > 0:
		vol := *keyed.Volume
		stub.Volume = &vol
	case keyed.Volume == nil && stub.VolYear != nil:
		// A citation by year alone.
	default:
		return nil, false
	}
	stub.Cite = buildStandardCite(&keyed, entry)
	return stub, true
}

// heldUnderAlternate reports whether a US source knows the reporter under one
// of its alternate spellings (legalhist.reporters_abbreviations). The failure
// tiers are read off the standard forms alone (issue #290), so a reporter the
// sources hold only under an alternate -- Story's circuit court reports, in
// the FreeLaw crosswalk as "Story" -- reports reporter_absent for every
// citation the alternate probes missed. Those are misses in a reporter a
// source holds, and get no stub.
func heldUnderAlternate(alternates []string, ix *citeIndex) bool {
	held, _ := ix.reached(alternates)
	return held
}

// linkStub records a link to the stub keyed by cite, one already in the
// registry. The key is recorded both as StubCite, the column the stub is
// joined on, and as CiteLinked, the cite string that matched, which is what
// every other successful probe records.
func linkStub(result *citations.LinkResult, cite string) *citations.LinkResult {
	result.Status = citations.StatusLinkedStub
	result.MatchTier = citations.TierStubDirect
	result.StubCite = &cite
	result.CiteLinked = &cite
	return result
}

// linkNewStub records a link to a stub the cascade made from the citation.
// The stub goes on the result with the link, and the ledger registers it
// before it saves the link.
func linkNewStub(result *citations.LinkResult, stub *citations.StubCase) *citations.LinkResult {
	result.Stub = stub
	return linkStub(result, stub.Cite)
}
