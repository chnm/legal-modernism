package linker

import (
	"testing"

	"github.com/google/uuid"
	"github.com/lmullen/legal-modernism/go/citations"
	"github.com/stretchr/testify/assert"
)

// TestReadings covers the order in which a spelling's two readings are tried
// (issues #401 and #461): by the citing document's date, then by its
// jurisdiction.
func TestReadings(t *testing.T) {
	newRep, bosPul := "New Rep.", "Bos & Pul"
	// "N. R." is the New Reports of 1862, and before that Bosanquet &
	// Puller's New Reports, which the English Reports file under Bos & Pul.
	nr := &citations.WhitelistEntry{ReporterStandard: &newRep, UK: true, Jurisdiction: "uk:mc", YearStart: 1862,
		Fallback: &citations.WhitelistEntry{ReporterStandard: &bosPul, UK: true, Jurisdiction: "uk:cp", YearStart: 1796}}
	johnsNY, johnsVC := "Johns.", "Johns"
	// "John." is Johnson's New York Reports, and in an English book
	// Johnson's Vice-Chancellor's Reports.
	john := &citations.WhitelistEntry{ReporterStandard: &johnsNY, Jurisdiction: "us:ny", YearStart: 1806,
		Fallback: &citations.WhitelistEntry{ReporterStandard: &johnsVC, UK: true, Jurisdiction: "uk:vc", YearStart: 1859}}
	hillSC, hillNY := "Hill", "Hill (N.Y.)"
	hill := &citations.WhitelistEntry{ReporterStandard: &hillSC, Jurisdiction: "us:sc",
		Fallback: &citations.WhitelistEntry{ReporterStandard: &hillNY, Jurisdiction: "us:ny"}}
	plain := &citations.WhitelistEntry{ReporterStandard: &newRep, YearStart: 1862}

	cite := func(year int, jurisdiction string) *citations.UnlinkedCitation {
		c := &citations.UnlinkedCitation{ID: uuid.New(), SourceJurisdiction: jurisdiction}
		if year != 0 {
			c.SourceYear = &year
		}
		return c
	}
	std := func(e *citations.WhitelistEntry) string {
		if e == nil {
			return ""
		}
		return *e.ReporterStandard
	}

	tests := []struct {
		name        string
		entry       *citations.WhitelistEntry
		cite        *citations.UnlinkedCitation
		first, then string
	}{
		{"a book older than the spelling's own reporter reads the fallback only", nr, cite(1831, "uk"), "Bos & Pul", ""},
		{"a book of the reporter's first year can cite it", nr, cite(1862, "uk"), "New Rep.", "Bos & Pul"},
		{"a later book reads the spelling's own reporter first", nr, cite(1870, "uk"), "New Rep.", "Bos & Pul"},
		{"an undated book reads them in order", nr, cite(0, ""), "New Rep.", "Bos & Pul"},
		{"a book older than both reads them in order", nr, cite(1790, ""), "New Rep.", "Bos & Pul"},
		{"a book older than the fallback reads the spelling's own only", john, cite(1840, "uk"), "Johns.", ""},
		{"a British book reads the British reporter first", john, cite(1870, "uk"), "Johns", "Johns."},
		{"an American book carries no jurisdiction and reads them in order", john, cite(1870, ""), "Johns.", "Johns"},
		{"an opinion of the fallback's state reads it first", hill, cite(1850, "us:ny"), "Hill (N.Y.)", "Hill"},
		{"an opinion of the spelling's own state reads it first", hill, cite(1850, "us:sc"), "Hill", "Hill (N.Y.)"},
		{"an opinion of a third state reads them in order", hill, cite(1850, "us:mi"), "Hill", "Hill (N.Y.)"},
		{"a spelling with one reading keeps it, whatever its date", plain, cite(1831, "uk"), "New Rep.", ""},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			first, second := readings(tt.cite, tt.entry)
			assert.Equal(t, tt.first, std(first))
			assert.Equal(t, tt.then, std(second))
		})
	}
}

// A citation in a book older than the spelling's own reporter is linked
// through the fallback, and never to the later reporter's stub.
func TestLinkCitation_ReadingByDate(t *testing.T) {
	newRep, bosPul := "New Rep.", "Bos & Pul"
	whitelist := map[string]*citations.WhitelistEntry{
		"N. R.": {ReporterStandard: &newRep, UK: true, Jurisdiction: "uk:mc", YearStart: 1862,
			Fallback: &citations.WhitelistEntry{ReporterStandard: &bosPul, UK: true, Jurisdiction: "uk:cp", YearStart: 1796}},
	}
	erCites := map[string]citations.ERCase{"1 Bos & Pul 64": {ID: "bp-64", Cases: 1}}
	stubs := map[string]struct{}{"1 New Rep. 64": {}}
	tables := NewTables(whitelist, nil, nil, nil, nil, nil, nil, erCites, stubs, Years{})

	early := citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(1), ReporterAbbr: "N. R.", Page: 64, SourceYear: ptr(1831)}
	got := tables.Link(&early)
	assert.Equal(t, citations.StatusLinkedEnglishReports, got.Status, "a book of 1831 cites Bosanquet & Puller")
	assert.Equal(t, ptr("bp-64"), got.ERCaseID)

	late := citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(1), ReporterAbbr: "N. R.", Page: 64, SourceYear: ptr(1870)}
	got = tables.Link(&late)
	assert.Equal(t, citations.StatusLinkedStub, got.Status, "a book of 1870 cites the New Reports, which only the stubs hold")
	assert.Equal(t, ptr("1 New Rep. 64"), got.StubCite)
}
