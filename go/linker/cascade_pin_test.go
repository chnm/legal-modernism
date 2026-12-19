package linker

import (
	"testing"

	"github.com/google/uuid"
	"github.com/lmullen/legal-modernism/go/citations"
	"github.com/stretchr/testify/assert"
)

// pinTables builds tables over a small Missouri volume, with the names and
// lengths of its cases (issue #522).
//
//	223 Mo. 480  Barth v. Kansas City Elevated Railway Co., to page 510  (id 480)
//	223 Mo. 505  Doe v. Roe, a memorandum inside it, to page 506         (id 505)
//	223 Mo. 520  State ex rel. Hayes v. Seahorn, to page 560             (id 520)
//	223 Mo. 600  Morton v. Heidorn, one page                             (id 600)
//	223 Mo. 700  Lewis v. Pitman, to page 720, decided in 1920           (id 700)
func pinTables() *Tables {
	mo := "Mo."
	whitelist := map[string]*citations.WhitelistEntry{
		"Mo.":       {ReporterStandard: &mo},
		"Mo. l. c.": {ReporterStandard: &mo},
	}
	capCites := map[string]int64{"223 Mo. 480": 480, "223 Mo. 505": 505, "223 Mo. 520": 520, "223 Mo. 600": 600, "223 Mo. 700": 700}
	t := NewTables(whitelist, nil, capCites, nil, nil, nil, nil, nil, nil, Years{
		CAP: map[int64]int{480: 1909, 505: 1909, 520: 1909, 600: 1909, 700: 1920},
	})
	t.SetNames(Names{
		CAP: map[int64]string{
			480: "Barth v. Kansas City Elevated Railway Co.", 505: "Doe v. Roe",
			520: "State ex rel. Hayes v. Seahorn", 600: "Morton v. Heidorn", 700: "Lewis v. Pitman",
		},
		CAPPages: map[int64]int32{480: 30, 505: 1, 520: 40, 700: 20},
	})
	return t
}

func TestLinkCitation_PinCite(t *testing.T) {
	tables := pinTables()
	year := 1915
	cite := func(abbr string, page int, name string) citations.UnlinkedCitation {
		c := citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(223), ReporterAbbr: abbr, Page: page, SourceYear: &year}
		if name != "" {
			c.CaseName, c.CaseNameSource = name, citations.CaseNameDirect
		}
		return c
	}
	inherited := cite("Mo.", 490, "Barth v. Railroad")
	inherited.CaseNameSource = citations.CaseNameParallel

	tests := []struct {
		name       string
		cite       citations.UnlinkedCitation
		wantStatus string
		wantTier   string
		wantCAP    int64
		wantCheck  string
	}{
		{"one party of the printed name agrees with the case that holds the page",
			cite("Mo.", 490, "Barth v. Railroad"), citations.StatusLinkedCAP, citations.TierCAPNamePin, 480, "partial"},
		{"a one-party name agrees with the case that holds the page",
			cite("Mo.", 530, "Seahorn"), citations.StatusLinkedCAP, citations.TierCAPNamePin, 520, "single"},
		{"a page inside a case with no name and no marker is not linked",
			cite("Mo.", 490, ""), citations.StatusNoMatch, citations.TierUSPageAbsent, 0, ""},
		{"a citation that says it is a pin cite links with no name",
			cite("Mo. l. c.", 490, ""), citations.StatusLinkedCAP, citations.TierCAPPinMarked, 480, ""},
		{"a marked pin cite whose name differs from the case's is not linked",
			cite("Mo. l. c.", 490, "Brown v. Clark"), citations.StatusNoMatch, citations.TierUSPageAbsent, 0, ""},
		{"a name that differs is not linked",
			cite("Mo.", 490, "Brown v. Clark"), citations.StatusNoMatch, citations.TierUSPageAbsent, 0, ""},
		{"a name inherited from the citation before is not evidence",
			inherited, citations.StatusNoMatch, citations.TierUSPageAbsent, 0, ""},
		{"a page two cases hold is not linked",
			cite("Mo. l. c.", 506, ""), citations.StatusNoMatch, citations.TierUSPageAbsent, 0, ""},
		{"a page past the end of the case before it is not linked",
			cite("Mo. l. c.", 580, ""), citations.StatusNoMatch, citations.TierUSPageAbsent, 0, ""},
		{"a case of one page holds no interior page",
			cite("Mo. l. c.", 601, ""), citations.StatusNoMatch, citations.TierUSPageAbsent, 0, ""},
		{"a case decided after the citing opinion is not linked",
			cite("Mo. l. c.", 710, ""), citations.StatusNoMatch, citations.TierUSPageAbsent, 0, ""},
		{"an unlisted spelling with a marker is read without it",
			cite("Mo., at page", 490, ""), citations.StatusLinkedCAP, citations.TierCAPPinMarked, 480, ""},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := linkCitation(&tt.cite, tables)
			assert.Equal(t, tt.wantStatus, got.Status)
			assert.Equal(t, tt.wantTier, got.MatchTier)
			if tt.wantCAP == 0 {
				assert.Nil(t, got.CAPCaseID)
				return
			}
			if assert.NotNil(t, got.CAPCaseID) {
				assert.Equal(t, tt.wantCAP, *got.CAPCaseID)
			}
			assert.Equal(t, tt.wantCheck, got.NameCheck)
		})
	}
}

// Without the cases' lengths nothing is linked by the page it falls on.
func TestLinkCitation_PinCiteWithoutPagesLoaded(t *testing.T) {
	tables := pinTables()
	tables.names.capPages = nil
	c := citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(223), ReporterAbbr: "Mo. l. c.", Page: 490}
	got := linkCitation(&c, tables)
	assert.Equal(t, citations.StatusNoMatch, got.Status)
	assert.Equal(t, citations.TierUSPageAbsent, got.MatchTier)
}

func TestPinMarked(t *testing.T) {
	for abbr, want := range map[string]bool{
		"Mo. l. c.":        true,
		"Mo. App. l. c.":   true,
		"Mo. loc. cit.":    true,
		"N. Y., at page":   true,
		"U. S., page":      true,
		"U. S. at page":    true,
		"N. C., at p.":     true,
		"N. Y., and page":  true,
		"Ohio St., pages":  true,
		"M. & W. at":       true,
		"App. Cas. p.":     true,
		"Q. B. D. at pp.":  true,
		"Mo.":              false,
		"Mo. App.":         false,
		"Ohio N. P.":       false, // the Ohio Nisi Prius Reports
		"L. C.":            false, // the Lower Canada Reports
		"Camp.":            false,
		"Abb. Pr.":         false,
		"Texas Crim. App.": false,
	} {
		assert.Equal(t, want, pinMarked(abbr), abbr)
	}
}

// stateTables builds tables in which "How." is Howard's United States Reports
// and, in a New York opinion, Howard's Practice Reports (issue #522).
//
//	9 How. 342      United States v. Roe  (id 1)
//	9 How. Pr. 342  Smith v. Jones        (id 2)
//	9 How. Pr. 100  Brown v. Clark        (id 3)
//	9 How. 500      Ward v. Hill          (id 4)
//	1 How. Pr. (n.s.) 10  a case of 1884  (id 5)
func stateTables() *Tables {
	how, howPr, howNS := "How.", "How. Pr.", "How. Pr. (n.s.)"
	whitelist := map[string]*citations.WhitelistEntry{
		"How.": {ReporterStandard: &how, Jurisdiction: "us:us", StateReadings: map[string]*citations.WhitelistEntry{
			"us:ny": {ReporterStandard: &howPr, Jurisdiction: "us:ny", YearStart: 1844},
		}},
		"How. N. S.": {ReporterStandard: &how, Jurisdiction: "us:us", StateReadings: map[string]*citations.WhitelistEntry{
			"us:ny": {ReporterStandard: &howNS, Jurisdiction: "us:ny", YearStart: 1884},
		}},
	}
	capCites := map[string]int64{"9 How. 342": 1, "9 How. Pr. 342": 2, "9 How. Pr. 100": 3, "9 How. 500": 4, "1 How. Pr. (n.s.) 10": 5, "1 How. 10": 6}
	t := NewTables(whitelist, nil, capCites, nil, nil, nil, nil, nil, nil, Years{
		CAP: map[int64]int{1: 1850, 2: 1854, 3: 1854, 4: 1850, 5: 1884, 6: 1843},
	})
	t.SetNames(Names{CAP: map[int64]string{1: "United States v. Roe", 2: "Smith v. Jones", 3: "Brown v. Clark", 4: "Ward v. Hill"}})
	return t
}

func TestLinkCitation_StateReading(t *testing.T) {
	tables := stateTables()
	cite := func(abbr string, vol, page int, state string, year int, name string) citations.UnlinkedCitation {
		c := citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(vol), ReporterAbbr: abbr, Page: page, SourceJurisdiction: state, SourceYear: &year}
		if name != "" {
			c.CaseName, c.CaseNameSource = name, citations.CaseNameDirect
		}
		return c
	}
	tests := []struct {
		name       string
		cite       citations.UnlinkedCitation
		wantCAP    int64
		wantLinked string
	}{
		{"in the state the spelling is the state's reporter",
			cite("How.", 9, 342, "us:ny", 1870, ""), 2, "9 How. Pr. 342"},
		{"in another state it is the spelling's own",
			cite("How.", 9, 342, "us:al", 1870, ""), 1, "9 How. 342"},
		{"a treatise has no state",
			cite("How.", 9, 342, "", 1870, ""), 1, "9 How. 342"},
		{"a page the state's reporter does not begin a case on is read as before",
			cite("How.", 9, 500, "us:ny", 1870, ""), 4, "9 How. 500"},
		{"a printed name that differs from the state reporter's case is read as before",
			cite("How.", 9, 342, "us:ny", 1870, "United States v. Roe"), 1, "9 How. 342"},
		{"a printed name that agrees with the state reporter's case",
			cite("How.", 9, 342, "us:ny", 1870, "Smith v. Jones"), 2, "9 How. Pr. 342"},
		{"a reporter that began after the citing opinion is not what it cites",
			cite("How. N. S.", 1, 10, "us:ny", 1870, ""), 6, "1 How. 10"},
		{"and is once it has begun",
			cite("How. N. S.", 1, 10, "us:ny", 1890, ""), 5, "1 How. Pr. (n.s.) 10"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := linkCitation(&tt.cite, tables)
			assert.Equal(t, citations.StatusLinkedCAP, got.Status)
			if assert.NotNil(t, got.CAPCaseID) {
				assert.Equal(t, tt.wantCAP, *got.CAPCaseID)
			}
			if assert.NotNil(t, got.CiteLinked) {
				assert.Equal(t, tt.wantLinked, *got.CiteLinked)
			}
		})
	}
}

// A spelling the whitelist does not list takes the state readings of the
// listed spelling it reduces to, whichever of the agreeing rows carries them.
func TestSpellingIndex_KeepsStateReadings(t *testing.T) {
	pick, pickle := "Pick.", "Pickle"
	whitelist := map[string]*citations.WhitelistEntry{
		"Pick":  {ReporterStandard: &pick},
		"Pick.": {ReporterStandard: &pick, StateReadings: map[string]*citations.WhitelistEntry{"us:tn": {ReporterStandard: &pickle}}},
		"PICK.": {ReporterStandard: &pick},
	}
	ix := newSpellingIndex(whitelist)
	e, ok := ix.resolve("Pick. at p.")
	if assert.True(t, ok) {
		assert.Equal(t, "Pick.", *e.ReporterStandard)
		assert.Contains(t, e.StateReadings, "us:tn")
	}
}
