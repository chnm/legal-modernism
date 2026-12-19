package linker

import (
	"testing"

	"github.com/google/uuid"
	"github.com/lmullen/legal-modernism/go/citations"
	"github.com/stretchr/testify/assert"
)

// The result records the reporter the citation was read as, which is not
// always the reporter the whitelist lists its spelling for (issues #530 and
// #531). The stub registry and the dashboards count a citation under it, so a
// link made under a spelling's second reading must not be laid to its first.
func TestLinkCitation_ReporterStandard(t *testing.T) {
	// "H. L." is the Law Reports' appeals, which no source holds, and then
	// Clark's House of Lords Cases, which the English Reports do.
	lr, hlc := "L. R. H. L.", "HLC"
	stat, mass := "Stat. Vict.", "Mass."
	whitelist := map[string]*citations.WhitelistEntry{
		"H. L.": {ReporterStandard: &lr, UK: true, FallbackAnyMiss: true,
			Fallback: &citations.WhitelistEntry{ReporterStandard: &hlc, UK: true}},
		"Vict.": {ReporterStandard: &stat, UK: true, Statute: true},
		"Mass.": {ReporterStandard: &mass},
		"ibid.": {Junk: true},
	}
	erCites := map[string]citations.ERCase{"3 HLC 100": {ID: "hlc-100", Cases: 1}}
	stubs := map[string]struct{}{"3 L. R. H. L. 100": {}, "5 L. R. H. L. 50": {}}
	tables := NewTables(whitelist, nil, map[string]int64{"12 Mass. 100": 100}, nil, nil, nil, nil, erCites, stubs, Years{})
	tables.SetNames(Names{ER: map[string]citations.ERNames{"hlc-100": {Title: "Egerton v Brownlow"}}})

	cite := func(vol int, abbr string, page int, name string) citations.UnlinkedCitation {
		c := citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(vol), ReporterAbbr: abbr, Page: page, CaseName: name}
		if name != "" {
			c.CaseNameSource = citations.CaseNameDirect
		}
		return c
	}

	tests := []struct {
		name       string
		cite       citations.UnlinkedCitation
		wantStatus string
		want       *string
	}{
		{"a link under the spelling's own reading",
			cite(12, "Mass.", 100, ""), citations.StatusLinkedCAP, &mass},
		{"a miss under it",
			cite(12, "Mass.", 101, ""), citations.StatusNoMatch, &mass},
		{"a stub of the first reading",
			cite(3, "H. L.", 100, ""), citations.StatusLinkedStub, &lr},
		{"the second reading, taken for the printed name, is the reporter read",
			cite(3, "H. L.", 100, "Egerton v. Brownlow"), citations.StatusLinkedEnglishReports, &hlc},
		{"a miss the second reading does not mend stays with the first",
			cite(7, "H. L.", 10, ""), citations.StatusNoMatch, &lr},
		{"a statute is read as its statute row",
			cite(3, "Vict.", 4, ""), citations.StatusSkippedStatute, &stat},
		{"junk is read as nothing",
			cite(3, "ibid.", 4, ""), citations.StatusSkippedJunk, nil},
		{"and so is a spelling nothing lists",
			cite(3, "Wxyz.", 4, ""), citations.StatusSkippedNotWhitelisted, nil},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := tables.Link(&tt.cite)
			assert.Equal(t, tt.wantStatus, got.Status)
			if tt.want == nil {
				assert.Nil(t, got.ReporterStandard)
			} else if assert.NotNil(t, got.ReporterStandard) {
				assert.Equal(t, *tt.want, *got.ReporterStandard)
			}
		})
	}

	// A spelling read as what it means in the citing state.
	st := stateTables()
	year := 1870
	c := citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(9), ReporterAbbr: "How.", Page: 342, SourceJurisdiction: "us:ny", SourceYear: &year}
	if got := linkCitation(&c, st); assert.NotNil(t, got.ReporterStandard) {
		assert.Equal(t, "How. Pr.", *got.ReporterStandard, "the state's reporter")
	}
	c.SourceJurisdiction = "us:al"
	if got := linkCitation(&c, st); assert.NotNil(t, got.ReporterStandard) {
		assert.Equal(t, "How.", *got.ReporterStandard, "the spelling's own elsewhere")
	}

	// A spelling nothing reads, linked by the printed name to the reporter it
	// is near (issue #506).
	c = citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(12), ReporterAbbr: "Masa.", Page: 100,
		CaseName: "Smith v. Jones", CaseNameSource: citations.CaseNameDirect}
	if got := linkCitation(&c, nearTables()); assert.NotNil(t, got.ReporterStandard) {
		assert.Equal(t, "Mass.", *got.ReporterStandard)
	}
}
