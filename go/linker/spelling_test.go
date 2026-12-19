package linker

import (
	"testing"

	"github.com/google/uuid"
	"github.com/lmullen/legal-modernism/go/citations"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestCanonSpelling(t *testing.T) {
	tests := []struct{ in, want string }{
		{"Kans.", "Kans"},
		{"Kans", "Kans"},
		{"W, R.", "WR"},
		{"W. R.", "WR"},
		{"Cromp.& J.", "Cromp&J"},
		{"Keen,", "Keen"},
		{"M'Clel. & Y.", "McClel&Y"},
		{"McClel. & Y.", "McClel&Y"},
		{"(Q B.", "QB"},
		{"Camp).", "Camp"},
		{"Sim. (N. S.)", "Sim(NS)"},
		{"ch.", "ch"},
		{"Ch.", "Ch"},
	}
	for _, tt := range tests {
		assert.Equal(t, tt.want, canonSpelling(tt.in), tt.in)
	}
}

// spellingWhitelist is a small whitelist with the kinds of row the index has
// to tell apart.
func spellingWhitelist() map[string]*citations.WhitelistEntry {
	std := func(s, jurisdiction string) *citations.WhitelistEntry {
		return &citations.WhitelistEntry{ReporterStandard: &s, Jurisdiction: jurisdiction, UK: jurisdiction == "uk:kb"}
	}
	return map[string]*citations.WhitelistEntry{
		"Kans.":       std("Kan.", "us:ks"),
		"Keen,":       std("Keen", "uk:kb"), // a row the detector can no longer reach: it trims the comma
		"East.":       std("East", "uk:kb"),
		"East":        std("East", "uk:kb"),
		"M. & W.":     std("M & W", "uk:kb"),
		"Allen":       std("Allen", "us:ma"),
		"App. Div.":   std("A.D.", "us:ny"),
		"App. Cas.":   std("L.R.A.C.", "uk:kb"),
		"Wend.":       std("Wend.", "us:ny"),
		"Sim.":        std("Sim", "uk:kb"),
		"Sim. N. S.":  {Junk: true},
		"Sim N S":     std("Sim NS", "uk:kb"), // disagrees with the row above: resolves nothing
		"Tidd,":       {Junk: true},
		"D":           std("Dan", "uk:kb"),
		"Smith":       std("Smith Pa.", "us:pa"),
		"Hill (N.Y.)": std("Hill (N.Y.)", "us:ny"),
		"Hill":        std("Hill", "us:sc"),
	}
}

func TestSpellingIndexResolve(t *testing.T) {
	ix := newSpellingIndex(spellingWhitelist())
	tests := []struct {
		name string
		abbr string
		want string // reporter_standard, "JUNK", or "" for unresolved
	}{
		{"a period left off", "Kans", "Kan."},
		{"a row with a comma the detector trims", "Keen", "Keen"},
		{"a junk row with a comma", "Tidd", "JUNK"},
		{"a comma for a period", "M, & W.", "M & W"},
		{"an unbalanced parenthesis", "(M & W.", "M & W"},
		{"a trailing Rep.", "East. Rep.", "East"},
		{"a trailing R.", "Wend. R.", "Wend."},
		{"a pin marker", "M. & W. at p.", "M & W"},
		{"a pin marker, pp.", "M. & W. at pp.", "M & W"},
		{"a state in parentheses, of the reporter's state", "Allen,(Mass.)", "Allen"},
		{"a state in parentheses with a comma", "App. Div. (N. Y.)", "A.D."},
		{"a state and a trailing R.", "Wend. (N. Y.), R.", "Wend."},
		{"a parenthetical cut short by the OCR", "Allen (Mass.(", "Allen"},
		{"a listed spelling with its own parenthetical", "Hill (N. Y.)", "Hill (N.Y.)"},

		{"a state that is not the reporter's", "App. Cas. (D. C.)", ""},
		{"a state that is not the reporter's, again", "Smith (N. H.)", ""},
		{"a series is not a place", "Sim. (N. S.)", ""},
		{"a court is not a place", "M. & W. (C. A.)", ""},
		{"rows that disagree resolve nothing", "Sim. N. S", ""},
		{"too short to read", "D.", ""},
		{"case is kept", "kans", ""},
		{"an unknown spelling", "Poteos", ""},
		{"nothing left after the trailing word", "Rep.", ""},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			e, ok := ix.resolve(tt.abbr)
			if tt.want == "" {
				assert.False(t, ok, "%q should not resolve, got %+v", tt.abbr, e)
				return
			}
			require.True(t, ok, "%q should resolve", tt.abbr)
			if tt.want == "JUNK" {
				assert.True(t, e.Junk)
				return
			}
			require.NotNil(t, e.ReporterStandard)
			assert.Equal(t, tt.want, *e.ReporterStandard)
		})
	}
}

// The cascade reads an unlisted spelling through the index, and a listed one
// exactly as before.
func TestLinkCitation_UnlistedSpelling(t *testing.T) {
	tables := NewTables(spellingWhitelist(), nil,
		map[string]int64{"5 Kan. 10": 510, "3 Allen 20": 320},
		nil, nil, nil, nil,
		map[string]citations.ERCase{"2 Keen 59": {ID: "keen-59", Cases: 1}},
		nil, Years{})

	link := func(vol int, abbr string, page int) *citations.LinkResult {
		c := citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(vol), ReporterAbbr: abbr, Page: page}
		return tables.Link(&c)
	}

	got := link(5, "Kans", 10)
	assert.Equal(t, citations.StatusLinkedCAP, got.Status)
	assert.Equal(t, ptr("5 Kan. 10"), got.CiteLinked)

	got = link(2, "Keen", 59)
	assert.Equal(t, citations.StatusLinkedEnglishReports, got.Status)
	assert.Equal(t, ptr("keen-59"), got.ERCaseID)

	got = link(3, "Allen,(Mass.)", 20)
	assert.Equal(t, citations.StatusLinkedCAP, got.Status)

	got = link(1, "Tidd", 300)
	assert.Equal(t, citations.StatusSkippedJunk, got.Status, "a junk row read through the index is junk")

	got = link(1, "Poteos", 5)
	assert.Equal(t, citations.StatusSkippedNotWhitelisted, got.Status)

	got = link(4, "App. Cas. (D. C.)", 100)
	assert.Equal(t, citations.StatusSkippedNotWhitelisted, got.Status,
		"the Court of Appeals of the District of Columbia is not the English Appeal Cases")
}
