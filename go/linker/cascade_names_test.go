package linker

import (
	"testing"

	"github.com/google/uuid"
	"github.com/lmullen/legal-modernism/go/citations"
	"github.com/stretchr/testify/assert"
)

// namedTables builds tables over a small Massachusetts volume and a small
// volume of the Term Reports, with the names of their cases (issue #323).
//
//	12 Mass. 100  Smith v. Jones         (id 100)
//	12 Mass. 150  Brown v. Clark         (id 150)
//	12 Mass. 200  Ward v. Hill, and Dole v. Stone, a memorandum (ids 200, 201)
//	12 Mass. 300  Smith v. Jones, again  (id 300)
//	12 Mass. 400  In re Kahley           (id 400)
//
//	3 TR 374  Duffield against Scott     (er-374)
//	3 TR 377  Hyde against Hill          (er-377)
//	3 TR 400  Rex v Cooke and Doe v Roe  (er-400a, er-400b)
func namedTables() *Tables {
	mass, tr := "Mass.", "TR"
	whitelist := map[string]*citations.WhitelistEntry{
		"Mass.": {ReporterStandard: &mass},
		"T. R.": {ReporterStandard: &tr, UK: true},
	}
	capCites := map[string]int64{"12 Mass. 100": 100, "12 Mass. 150": 150, "12 Mass. 300": 300, "12 Mass. 400": 400}
	capShared := map[string][]citations.SharedCase{"12 Mass. 200": {{ID: 200, Pages: 9}, {ID: 201, Pages: 1}}}
	erCites := map[string]citations.ERCase{
		"3 TR 374": {ID: "er-374", Cases: 1},
		"3 TR 377": {ID: "er-377", Cases: 1},
		"3 TR 400": {Ambiguous: true, Cases: 2, IDs: []string{"er-400a", "er-400b"}},
	}
	t := NewTables(whitelist, nil, capCites, capShared, nil, nil, nil, erCites, nil, Years{
		CAP: map[int64]int{100: 1815, 150: 1815, 200: 1815, 201: 1815, 300: 1815, 400: 1815},
		ER:  map[string]int{"er-374": 1789, "er-377": 1789, "er-400a": 1789, "er-400b": 1789},
	})
	t.SetNames(Names{
		CAP: map[int64]string{100: "Smith v. Jones", 150: "Brown v. Clark", 200: "Ward v. Hill", 201: "Dole v. Stone", 300: "Smith v. Jones", 400: "In re Kahley"},
		ER: map[string]citations.ERNames{
			"er-374":  {Name: "Duffield against Scott", Title: "Duffield v Scott"},
			"er-377":  {Name: "Hyde against Hill", Title: "Hyde v Hill"},
			"er-400a": {Name: "The King against Cooke", Title: "Rex v Cooke"},
			"er-400b": {Name: "Doe on the demise of Smith against Roe", Title: "Doe d Smith v Roe"},
		},
	})
	return t
}

func TestLinkCitation_PrintedName(t *testing.T) {
	tables := namedTables()
	mass := func(page int, name string) citations.UnlinkedCitation {
		return citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(12), ReporterAbbr: "Mass.", Page: page,
			CaseName: name, CaseNameSource: citations.CaseNameDirect}
	}
	tr := func(page int, name string) citations.UnlinkedCitation {
		return citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(3), ReporterAbbr: "T. R.", Page: page,
			CaseName: name, CaseNameSource: citations.CaseNameDirect}
	}

	tests := []struct {
		name       string
		cite       citations.UnlinkedCitation
		wantStatus string
		wantTier   string
		wantCAP    int64
		wantER     string
		wantLinked string
		wantCheck  string
	}{
		{"the name agrees with the case at the cite",
			mass(150, "Brown v. Clark"), citations.StatusLinkedCAP, citations.TierCAPDirect, 150, "", "12 Mass. 150", "full"},
		{"no printed name links as before",
			mass(150, ""), citations.StatusLinkedCAP, citations.TierCAPDirect, 150, "", "12 Mass. 150", ""},
		{"one party of two is agreement enough at the cite",
			mass(150, "added v. Clark"), citations.StatusLinkedCAP, citations.TierCAPDirect, 150, "", "12 Mass. 150", "partial"},

		{"a pin cite into the case of the printed name",
			mass(160, "Brown v. Clark"), citations.StatusLinkedCAP, citations.TierCAPNamePin, 150, "", "12 Mass. 150", "full"},
		{"a pin cite that lands on another case's first page",
			mass(150, "Smith v. Jones"), citations.StatusLinkedCAP, citations.TierCAPNamePin, 100, "", "12 Mass. 100", "full"},
		{"a misread page: the named case begins later",
			mass(120, "Brown v. Clark"), citations.StatusLinkedCAP, citations.TierCAPNamePage, 150, "", "12 Mass. 150", "full"},
		{"two cases of the name: the last that begins before the page",
			mass(310, "Smith v. Jones"), citations.StatusLinkedCAP, citations.TierCAPNamePin, 300, "", "12 Mass. 300", "full"},
		{"two cases of the name and neither begins before the page",
			mass(50, "Smith v. Jones"), citations.StatusNoMatch, citations.TierUSPageAbsent, 0, "", "", ""},
		{"a one-party name finds a one-party case",
			mass(410, "In re Kahley"), citations.StatusLinkedCAP, citations.TierCAPNamePin, 400, "", "12 Mass. 400", "single"},
		{"a one-party name does not find a two-party case by a surname",
			mass(160, "Ex parte Clark"), citations.StatusNoMatch, citations.TierUSPageAbsent, 0, "", "", ""},
		{"one party of two finds nothing elsewhere in the volume",
			mass(160, "Brown v. Robinson"), citations.StatusNoMatch, citations.TierUSPageAbsent, 0, "", "", ""},

		{"another case's name at the cite, and no case of that name: refused",
			mass(150, "Parker v. Lowell"), citations.StatusNoMatch, citations.TierUSNameMismatch, 0, "", "", "mismatch"},
		{"a name inherited from the cite before is not held against the link",
			func() citations.UnlinkedCitation {
				c := mass(150, "Parker v. Lowell")
				c.CaseNameSource = citations.CaseNameParallel
				return c
			}(), citations.StatusLinkedCAP, citations.TierCAPDirect, 150, "", "12 Mass. 150", ""},
		{"a bare word is not held against the link",
			mass(150, "Coventry"), citations.StatusLinkedCAP, citations.TierCAPDirect, 150, "", "12 Mass. 150", ""},

		{"a shared cite: the name picks the memorandum over the longest",
			mass(200, "Dole v. Stone"), citations.StatusLinkedCAP, citations.TierCAPSharedName, 201, "", "12 Mass. 200", "full"},
		{"a shared cite with no name: the longest, as before",
			mass(200, ""), citations.StatusLinkedCAP, citations.TierCAPSharedLongest, 200, "", "12 Mass. 200", ""},
		{"a shared cite, a name that is neither's, found elsewhere",
			mass(200, "Brown v. Clark"), citations.StatusLinkedCAP, citations.TierCAPNamePin, 150, "", "12 Mass. 150", "full"},

		{"English Reports: the name agrees",
			tr(377, "Hyde v. Hill"), citations.StatusLinkedEnglishReports, citations.TierERDirect, 0, "er-377", "3 TR 377", "full"},
		{"English Reports: a pin cite that lands on another case's first page",
			tr(377, "Duffield v. Scott"), citations.StatusLinkedEnglishReports, citations.TierERNamePin, 0, "er-374", "3 TR 374", "full"},
		{"English Reports: a misread page",
			tr(370, "Hyde v. Hill"), citations.StatusLinkedEnglishReports, citations.TierERNamePage, 0, "er-377", "3 TR 377", "full"},
		{"English Reports: the name picks among cases sharing a page",
			tr(400, "R. v. Cooke"), citations.StatusLinkedEnglishReports, citations.TierERSharedName, 0, "er-400a", "3 TR 400", "full"},
		{"English Reports: a shared page with no name stays ambiguous",
			tr(400, ""), citations.StatusNoMatch, citations.TierUKPageAmbiguous, 0, "", "", ""},
		{"English Reports: a shared page and a name that is neither's stays ambiguous",
			tr(400, "Parker v. Lowell"), citations.StatusNoMatch, citations.TierUKPageAmbiguous, 0, "", "", ""},
		{"English Reports: another case's name, refused",
			tr(377, "Parker v. Lowell"), citations.StatusNoMatch, citations.TierUKNameMismatch, 0, "", "", "mismatch"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := tables.Link(&tt.cite)
			assert.Equal(t, tt.wantStatus, got.Status)
			assert.Equal(t, tt.wantTier, got.MatchTier)
			assert.Equal(t, tt.wantCheck, got.NameCheck)
			if tt.wantCAP != 0 {
				if assert.NotNil(t, got.CAPCaseID) {
					assert.Equal(t, tt.wantCAP, *got.CAPCaseID)
				}
			} else {
				assert.Nil(t, got.CAPCaseID)
			}
			if tt.wantER != "" {
				if assert.NotNil(t, got.ERCaseID) {
					assert.Equal(t, tt.wantER, *got.ERCaseID)
				}
			} else {
				assert.Nil(t, got.ERCaseID)
			}
			if tt.wantLinked != "" {
				if assert.NotNil(t, got.CiteLinked) {
					assert.Equal(t, tt.wantLinked, *got.CiteLinked)
				}
			} else {
				assert.Nil(t, got.CiteLinked)
			}
		})
	}
}

// Without names loaded the cascade is exactly what it was: a printed name on
// the citation changes nothing.
func TestLinkCitation_PrintedNameWithoutNamesLoaded(t *testing.T) {
	mass := "Mass."
	tables := NewTables(map[string]*citations.WhitelistEntry{"Mass.": {ReporterStandard: &mass}},
		nil, map[string]int64{"12 Mass. 150": 150}, nil, nil, nil, nil, nil, nil, Years{})
	c := citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(12), ReporterAbbr: "Mass.", Page: 150,
		CaseName: "Parker v. Lowell", CaseNameSource: citations.CaseNameDirect}
	got := tables.Link(&c)
	assert.Equal(t, citations.StatusLinkedCAP, got.Status)
	assert.Equal(t, citations.TierCAPDirect, got.MatchTier)
	assert.Empty(t, got.NameCheck)
}

// A case of the printed name that was decided after the citing document is
// not linked by its name, and is not reported as an anachronism either: only
// its name pointed to it.
func TestLinkCitation_PrintedNameRespectsTheYearGate(t *testing.T) {
	tables := namedTables()
	c := citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(12), ReporterAbbr: "Mass.", Page: 160,
		CaseName: "Brown v. Clark", CaseNameSource: citations.CaseNameDirect, SourceYear: ptr(1800)}
	got := tables.Link(&c)
	assert.Equal(t, citations.StatusNoMatch, got.Status)
	assert.Equal(t, citations.TierUSPageAbsent, got.MatchTier)
}

// The printed name is evidence of the reporter too: when the spelling's own
// reading finds no case of the name and its other reading does, the other
// reading is what was meant. Bare "Ves." is Vesey Junior, but "1 Ves. 320"
// beside Debenham v. Ox is Vesey Senior.
func TestLinkCitation_PrintedNameChoosesTheReading(t *testing.T) {
	jun, sen := "Ves Jun", "Ves Sen"
	whitelist := map[string]*citations.WhitelistEntry{
		"Ves.": {ReporterStandard: &jun, UK: true, Fallback: &citations.WhitelistEntry{ReporterStandard: &sen, UK: true}},
	}
	erCites := map[string]citations.ERCase{
		"1 Ves Jun 320": {ID: "jun-320", Cases: 1},
		"1 Ves Sen 320": {ID: "sen-320", Cases: 1},
		"1 Ves Sen 127": {ID: "sen-127", Cases: 1},
	}
	tables := NewTables(whitelist, nil, nil, nil, nil, nil, nil, erCites, nil, Years{})
	tables.SetNames(Names{ER: map[string]citations.ERNames{
		"jun-320": {Title: "Scott v Fenhoulhet"},
		"sen-320": {Title: "Debenham v Ox"},
		"sen-127": {Title: "Peacock v Monk"},
	}})
	ves := func(page int, name string) citations.UnlinkedCitation {
		return citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(1), ReporterAbbr: "Ves.", Page: page,
			CaseName: name, CaseNameSource: citations.CaseNameDirect}
	}

	c := ves(320, "Debenham v. Ox")
	got := tables.Link(&c)
	assert.Equal(t, citations.StatusLinkedEnglishReports, got.Status)
	if assert.NotNil(t, got.ERCaseID) {
		assert.Equal(t, "sen-320", *got.ERCaseID, "the other reading holds the case of the printed name")
	}

	c = ves(320, "Scott v. Fenhoulhet")
	got = tables.Link(&c)
	if assert.NotNil(t, got.ERCaseID) {
		assert.Equal(t, "jun-320", *got.ERCaseID, "the spelling's own reading stands when its case has the name")
	}

	c = ves(320, "")
	got = tables.Link(&c)
	if assert.NotNil(t, got.ERCaseID) {
		assert.Equal(t, "jun-320", *got.ERCaseID, "with no name the spelling's own reading stands")
	}

	// A pin cite into the other reading's volume, found by the name.
	c = ves(130, "Peacock v. Monk")
	got = tables.Link(&c)
	assert.Equal(t, citations.TierERNamePin, got.MatchTier)
	if assert.NotNil(t, got.ERCaseID) {
		assert.Equal(t, "sen-127", *got.ERCaseID)
	}

	// A name neither reading has: the first reading's refusal stands.
	c = ves(320, "Parker v. Lowell")
	got = tables.Link(&c)
	assert.Equal(t, citations.StatusNoMatch, got.Status)
	assert.Equal(t, citations.TierUKNameMismatch, got.MatchTier)
}

// A stub of the first reading gives way to the second reading's case of the
// printed name (issue #328). Bare "H. Lds." is here the Law Reports' appeals,
// which no source holds, and then Clark's House of Lords Cases.
func TestLinkCitation_PrintedNameOverAStub(t *testing.T) {
	lr, hlc := "L. R. H. L.", "HLC"
	whitelist := map[string]*citations.WhitelistEntry{
		"H. Lds.": {ReporterStandard: &lr, UK: true,
			Fallback: &citations.WhitelistEntry{ReporterStandard: &hlc, UK: true}},
		// The same two readings, for a spelling that falls back after any
		// miss, as the whitelist has "H. L.".
		"H. L.": {ReporterStandard: &lr, UK: true, FallbackAnyMiss: true,
			Fallback: &citations.WhitelistEntry{ReporterStandard: &hlc, UK: true}},
	}
	erCites := map[string]citations.ERCase{
		"3 HLC 100": {ID: "hlc-100", Cases: 1},
		"3 HLC 200": {ID: "hlc-200", Cases: 1},
	}
	tables := NewTables(whitelist, nil, nil, nil, nil, nil, nil, erCites, nil, Years{})
	tables.SetNames(Names{ER: map[string]citations.ERNames{
		"hlc-100": {Title: "Egerton v Brownlow"},
		"hlc-200": {Title: "Jeffreys v Boosey"},
	}})
	hl := func(abbr string, page int, name string) citations.UnlinkedCitation {
		c := citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(3), ReporterAbbr: abbr, Page: page, CaseName: name}
		if name != "" {
			c.CaseNameSource = citations.CaseNameDirect
		}
		return c
	}

	c := hl("H. Lds.", 100, "Egerton v. Brownlow")
	got := tables.Link(&c)
	assert.Equal(t, citations.StatusLinkedEnglishReports, got.Status, "the second reading holds the case of the printed name")
	if assert.NotNil(t, got.ERCaseID) {
		assert.Equal(t, "hlc-100", *got.ERCaseID)
	}
	assert.Nil(t, got.Stub, "the first reading's stub is not carried onto the second reading's link")

	c = hl("H. Lds.", 100, "")
	got = tables.Link(&c)
	assert.Equal(t, citations.StatusLinkedStub, got.Status, "with no name the stub stands")
	if assert.NotNil(t, got.Stub) {
		assert.Equal(t, "3 L. R. H. L. 100", got.Stub.Cite)
	}

	c = hl("H. Lds.", 100, "Rylands v. Fletcher")
	got = tables.Link(&c)
	assert.Equal(t, citations.StatusLinkedStub, got.Status, "a name the second reading does not have leaves the stub")

	// A spelling that falls back after any miss: a stub is a miss in every
	// source, so the second reading's case at the cite is taken with no name
	// to support it (issue #533), and the stub stands where there is none.
	c = hl("H. L.", 200, "")
	got = tables.Link(&c)
	assert.Equal(t, citations.StatusLinkedEnglishReports, got.Status)
	if assert.NotNil(t, got.ERCaseID) {
		assert.Equal(t, "hlc-200", *got.ERCaseID)
	}
	c = hl("H. L.", 150, "")
	got = tables.Link(&c)
	assert.Equal(t, citations.StatusLinkedStub, got.Status, "no case of the second reading at the page")
	if assert.NotNil(t, got.StubCite) {
		assert.Equal(t, "3 L. R. H. L. 150", *got.StubCite)
	}
}

// A stub someone identified stands in for a case missing from a reporter a
// source holds (issue #459): the English Reports hold 14 East and skip
// Denison v. Richardson at page 291. The cascade makes no stub of its own
// there, since a miss in a held reporter is as likely a pin cite into a case
// that is there.
func TestLinkCitation_NamedStubFillsAGap(t *testing.T) {
	east, plowden := "East", "Plowden"
	whitelist := map[string]*citations.WhitelistEntry{
		"East":   {ReporterStandard: &east, UK: true},
		"Plowd.": {ReporterStandard: &plowden, UK: true, SingleVol: true, PagedVolumes: 2},
	}
	erCites := map[string]citations.ERCase{
		"14 East 289":   {ID: "bowring", Cases: 1},
		"14 East 301":   {ID: "bateman", Cases: 1},
		"14 East 310":   {Ambiguous: true, Cases: 2, IDs: []string{"one", "two"}},
		"1 Plowden 131": {ID: "browning", Cases: 1},
		"2 Plowden 450": {ID: "part-two", Cases: 1},
	}
	identified := map[string]struct{}{"14 East 291": {}, "1 Plowden 21": {}, "14 East 310": {}}
	tables := NewTables(whitelist, nil, nil, nil, nil, nil, nil, erCites, identified, Years{})
	cite := func(vol *int, abbr string, page int) *citations.LinkResult {
		c := citations.UnlinkedCitation{ID: uuid.New(), Volume: vol, ReporterAbbr: abbr, Page: page}
		return tables.Link(&c)
	}

	got := cite(ptr(14), "East", 291)
	assert.Equal(t, citations.StatusLinkedStub, got.Status, "a named stub where the held reporter has no case")
	if assert.NotNil(t, got.StubCite) {
		assert.Equal(t, "14 East 291", *got.StubCite)
	}

	got = cite(ptr(14), "East", 289)
	assert.Equal(t, citations.StatusLinkedEnglishReports, got.Status, "the source's own case comes first")

	got = cite(ptr(14), "East", 295)
	assert.Equal(t, citations.StatusNoMatch, got.Status, "no stub is made in a held reporter")
	assert.Equal(t, citations.TierUKPageAbsent, got.MatchTier)

	got = cite(ptr(14), "East", 310)
	assert.Equal(t, citations.StatusNoMatch, got.Status, "nor is any stub where the source holds cases at the page")
	assert.Equal(t, citations.TierUKPageAmbiguous, got.MatchTier)

	// Plowden is cited with no volume: the stub is keyed under volume 1, and
	// a page of the second part is found under volume 2.
	got = cite(nil, "Plowd.", 21)
	assert.Equal(t, citations.StatusLinkedStub, got.Status)
	if assert.NotNil(t, got.StubCite) {
		assert.Equal(t, "1 Plowden 21", *got.StubCite)
	}
	got = cite(nil, "Plowd.", 450)
	assert.Equal(t, citations.StatusLinkedEnglishReports, got.Status, "a page of the second part, cited with no volume")
	if assert.NotNil(t, got.ERCaseID) {
		assert.Equal(t, "part-two", *got.ERCaseID)
	}

	// The printed name is looked for only in the part the page falls in.
	// Buckley v. Rice Thomas, Plowd. 118, is in the pages the source lacks,
	// and Hare v. Bickley in the second part is not that case misprinted.
	tables.SetNames(Names{ER: map[string]citations.ERNames{
		"browning": {Title: "Browning v Beston"},
		"part-two": {Title: "Hare v Thomas Bickley"},
	}})
	named := func(page int, name string) *citations.LinkResult {
		c := citations.UnlinkedCitation{ID: uuid.New(), ReporterAbbr: "Plowd.", Page: page, CaseName: name, CaseNameSource: citations.CaseNameDirect}
		return tables.Link(&c)
	}
	got = named(118, "Bickley v. Thomas")
	assert.Equal(t, citations.StatusNoMatch, got.Status, "a like name in the other part is not searched for")
	got = named(460, "Hare v. Bickley")
	assert.Equal(t, citations.StatusLinkedEnglishReports, got.Status, "a pin cite into the second part is found by its name")
	if assert.NotNil(t, got.ERCaseID) {
		assert.Equal(t, "part-two", *got.ERCaseID)
	}
	got = named(120, "Browning v. Beston")
	assert.Equal(t, citations.StatusLinkedEnglishReports, got.Status, "and a page before the first part's first case is searched in the first part")
}

// TestLinkCitation_PrintedNameInAnotherVolume covers issue #249: a citation
// whose volume was misprinted, misread or left out is linked to the case of
// the printed name that begins on the cited page of another volume of the
// reporter, when exactly one does.
func TestLinkCitation_PrintedNameInAnotherVolume(t *testing.T) {
	mass, tr := "Mass.", "TR"
	whitelist := map[string]*citations.WhitelistEntry{
		"Mass.": {ReporterStandard: &mass},
		"T. R.": {ReporterStandard: &tr, UK: true},
	}
	// Brown v. Clark begins at page 150 of volume 12, and Smith v. Jones at
	// page 300 of volumes 12 and 14 both.
	capCites := map[string]int64{
		"12 Mass. 150": 12150, "12 Mass. 300": 12300,
		"13 Mass. 150": 13150, "13 Mass. 500": 13500,
		"14 Mass. 300": 14300,
	}
	erCites := map[string]citations.ERCase{
		"3 TR 377": {ID: "er-3-377", Cases: 1},
		"4 TR 100": {ID: "er-4-100", Cases: 1},
	}
	tables := NewTables(whitelist, nil, capCites, nil, nil, nil, nil, erCites, nil, Years{
		CAP: map[int64]int{12150: 1815, 12300: 1815, 13150: 1816, 13500: 1816, 14300: 1817},
	})
	tables.SetNames(Names{
		CAP: map[int64]string{12150: "Brown v. Clark", 12300: "Smith v. Jones", 13150: "Ward v. Hill", 13500: "Dole v. Stone", 14300: "Smith v. Jones"},
		ER: map[string]citations.ERNames{
			"er-3-377": {Title: "Hyde v Hill"},
			"er-4-100": {Title: "Doe v Roe"},
		},
	})
	cite := func(vol *int, abbr string, page int, name string) citations.UnlinkedCitation {
		return citations.UnlinkedCitation{ID: uuid.New(), Volume: vol, ReporterAbbr: abbr, Page: page,
			CaseName: name, CaseNameSource: citations.CaseNameDirect}
	}

	// "18 Mass. 150" for 12 Mass. 150: volume 18 is not in CAP at all.
	c := cite(ptr(18), "Mass.", 150, "Brown v. Clark")
	got := tables.Link(&c)
	assert.Equal(t, citations.StatusLinkedCAP, got.Status)
	assert.Equal(t, citations.TierCAPNameVolume, got.MatchTier)
	assert.Equal(t, ptr(int64(12150)), got.CAPCaseID)
	assert.Equal(t, ptr("12 Mass. 150"), got.CiteLinked)
	assert.Equal(t, "full", got.NameCheck)

	// "13 Mass. 150": the page begins another case in the cited volume, and
	// the case of the printed name begins on that page of volume 12.
	c = cite(ptr(13), "Mass.", 150, "Brown v. Clark")
	got = tables.Link(&c)
	assert.Equal(t, citations.TierCAPNameVolume, got.MatchTier)
	assert.Equal(t, ptr(int64(12150)), got.CAPCaseID)

	// The cited volume is searched first: a pin cite into it wins.
	c = cite(ptr(13), "Mass.", 510, "Dole v. Stone")
	got = tables.Link(&c)
	assert.Equal(t, citations.TierCAPNamePin, got.MatchTier)

	// Two volumes have a case of the name on the page: nothing says which.
	c = cite(ptr(13), "Mass.", 300, "Smith v. Jones")
	got = tables.Link(&c)
	assert.Equal(t, citations.StatusNoMatch, got.Status)
	assert.Equal(t, citations.TierUSPageAbsent, got.MatchTier)

	// One party of two is not enough to change volumes.
	c = cite(ptr(18), "Mass.", 150, "Brown v. Robinson")
	got = tables.Link(&c)
	assert.Equal(t, citations.StatusNoMatch, got.Status)

	// The right name on another page of another volume is not enough either.
	c = cite(ptr(18), "Mass.", 151, "Brown v. Clark")
	got = tables.Link(&c)
	assert.Equal(t, citations.StatusNoMatch, got.Status)

	// A case decided after the citing document is not found this way.
	c = cite(ptr(18), "Mass.", 150, "Brown v. Clark")
	c.SourceYear = ptr(1810)
	got = tables.Link(&c)
	assert.Equal(t, citations.StatusNoMatch, got.Status)

	// A citation with no volume at all, to a reporter of several.
	c = cite(nil, "Mass.", 150, "Brown v. Clark")
	got = tables.Link(&c)
	assert.Equal(t, citations.TierCAPNameVolume, got.MatchTier)
	assert.Equal(t, ptr(int64(12150)), got.CAPCaseID)

	// The English Reports: "4 T. R. 377" for 3 T. R. 377.
	c = cite(ptr(4), "T. R.", 377, "Hyde v. Hill")
	got = tables.Link(&c)
	assert.Equal(t, citations.StatusLinkedEnglishReports, got.Status)
	assert.Equal(t, citations.TierERNameVolume, got.MatchTier)
	assert.Equal(t, ptr("er-3-377"), got.ERCaseID)
	assert.Equal(t, ptr("3 TR 377"), got.CiteLinked)

	// Without a printed name nothing is searched.
	c = cite(ptr(18), "Mass.", 150, "")
	got = tables.Link(&c)
	assert.Equal(t, citations.StatusNoMatch, got.Status)
	assert.Equal(t, citations.TierUSVolumeAbsent, got.MatchTier)
}
