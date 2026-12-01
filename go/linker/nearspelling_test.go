package linker

import (
	"testing"

	"github.com/google/uuid"
	"github.com/lmullen/legal-modernism/go/citations"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestDeletions(t *testing.T) {
	assert.Nil(t, deletions("QB"), "too short to be one edit from anything")
	assert.ElementsMatch(t, []string{"Kan", "an", "Kn", "Ka"}, deletions("Kan"))
	// Seven characters or more: two deletions as well as one.
	got := deletions("Humphre")
	assert.Len(t, got, 1+7+21)
	assert.Contains(t, got, "Hmphre")
	assert.Contains(t, got, "Hmphr")
}

func TestSpellingForms(t *testing.T) {
	assert.Equal(t, []string{"Kmn."}, spellingForms("Kmn."))
	assert.Equal(t, []string{"Johns. Oh. (N. Y.)", "Johns. Oh."}, spellingForms("Johns. Oh. (N. Y.)"))
	assert.Equal(t, []string{"Enst. Rep.", "Enst"}, spellingForms("Enst. Rep."))
}

func TestNearIndexCandidates(t *testing.T) {
	kan, hum, dgmg, cp, ch, vict := "Kan.", "Hum.", "De G M & G", "Car & P", "Ch.", "Stat. Vict."
	whitelist := map[string]*citations.WhitelistEntry{
		"Kan.":          {ReporterStandard: &kan},
		"Kans.":         {ReporterStandard: &kan},
		"Humph.":        {ReporterStandard: &hum},
		"De G. M. & G.": {ReporterStandard: &dgmg, UK: true},
		"Car. & P.":     {ReporterStandard: &cp, UK: true},
		"Ch.":           {ReporterStandard: &ch, UK: true},
		"Vict. c.":      {ReporterStandard: &vict, Statute: true},
		"Cyc.":          {Junk: true},
	}
	ix := newNearIndex(whitelist, map[string]string{
		"Car & P":     "Carrington & Payne's Nisi Prius Reports",
		"Kan.":        "Kansas Reports",
		"Stat. Vict.": "Regnal-year statute citations, reign of Victoria",
		"Unlisted":    "A reporter with no listed spelling",
	})

	tests := []struct {
		spelling string
		want     []string
	}{
		{"Kmn.", []string{"Kan."}},                  // one letter for another
		{"KAN.", []string{"Kan."}},                  // the same but for case
		{"Huumph.", []string{"Hum."}},               // a letter more
		{"De G. Ms. & G.", []string{"De G M & G"}},  // one edit in a long spelling
		{"Do G. M. & G.", []string{"De G M & G"}},   // o for e
		{"Carrington & Payne", []string{"Car & P"}}, // the title written out
		{"Kmn. (Kans.)", []string{"Kan."}},          // without the parenthetical
		{"Cye.", nil},                               // near a junk spelling only
		{"Viet. c.", nil},                           // near a statute spelling only
		{"Oh.", []string{"Ch."}},                    // O for C
		{"Kb.", nil},                                // "Ch." is too short to be one edit from
		{"the said court", nil},
	}
	for _, tt := range tests {
		t.Run(tt.spelling, func(t *testing.T) {
			var got []string
			for _, e := range ix.candidates(tt.spelling) {
				got = append(got, *e.ReporterStandard)
			}
			assert.ElementsMatch(t, tt.want, got)
		})
	}

	// The entry a reporter is linked with has no second reading.
	for _, e := range ix.entries {
		assert.Nil(t, e.Fallback)
	}
}

// nearTables builds tables over one volume each of the Massachusetts and
// Mississippi Reports and of the Term Reports, with the names of their cases.
//
//	12 Mass. 100  Smith v. Jones      (id 100)
//	12 Mass. 150  Brown v. Clark      (id 150)
//	12 Mass. 400  In re Kahley        (id 400)
//	12 Mass. 500  Ward v. Hill        (id 500)
//	12 Miss. 500  Ward v. Hill        (id 900), another case of the same name
//
//	3 TR 374  Duffield against Scott  (er-374)
func nearTables() *Tables {
	mass, miss, tr := "Mass.", "Miss.", "TR"
	whitelist := map[string]*citations.WhitelistEntry{
		"Mass.":      {ReporterStandard: &mass},
		"Miss.":      {ReporterStandard: &miss},
		"Durn. & E.": {ReporterStandard: &tr, UK: true},
	}
	capCites := map[string]int64{"12 Mass. 100": 100, "12 Mass. 150": 150, "12 Mass. 400": 400, "12 Mass. 500": 500, "12 Miss. 500": 900}
	erCites := map[string]citations.ERCase{"3 TR 374": {ID: "er-374", Cases: 1}}
	t := NewTables(whitelist, nil, capCites, nil, nil, nil, nil, erCites, nil, Years{})
	t.SetNames(Names{
		CAP: map[int64]string{100: "Smith v. Jones", 150: "Brown v. Clark", 400: "In re Kahley", 500: "Ward v. Hill", 900: "Ward v. Hill"},
		ER:  map[string]citations.ERNames{"er-374": {Name: "Duffield against Scott", Title: "Duffield v Scott"}},
	})
	t.SetReporterTitles(map[string]string{"Mass.": "Massachusetts Reports", "Miss.": "Mississippi Reports", "TR": "Durnford & East's Term Reports"})
	return t
}

func TestLinkCitation_NearSpelling(t *testing.T) {
	tables := nearTables()
	cite := func(vol int, abbr string, page int, name, source string) citations.UnlinkedCitation {
		return citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(vol), ReporterAbbr: abbr, Page: page, CaseName: name, CaseNameSource: source}
	}
	direct := citations.CaseNameDirect

	tests := []struct {
		name       string
		c          citations.UnlinkedCitation
		wantStatus string
		wantTier   string
		wantCAP    int64
		wantER     string
	}{
		{"a misread spelling, the case of the printed name on the cited page",
			cite(12, "Masa.", 100, "Smith v. Jones", direct), citations.StatusLinkedCAP, citations.TierCAPNameSpelling, 100, ""},
		{"the same in the English Reports",
			cite(3, "Durn. & F.", 374, "Duffield v. Scott", direct), citations.StatusLinkedEnglishReports, citations.TierERNameSpelling, 0, "er-374"},
		{"the names disagree",
			cite(12, "Masa.", 100, "Brown v. Clark", direct), citations.StatusSkippedNotWhitelisted, "", 0, ""},
		{"the case of the printed name is in the volume but not on the cited page",
			cite(12, "Masa.", 160, "Brown v. Clark", direct), citations.StatusSkippedNotWhitelisted, "", 0, ""},
		{"no case begins on the cited page",
			cite(12, "Masa.", 101, "Smith v. Jones", direct), citations.StatusSkippedNotWhitelisted, "", 0, ""},
		{"no printed name",
			cite(12, "Masa.", 100, "", ""), citations.StatusSkippedNotWhitelisted, "", 0, ""},
		{"a name inherited from the citation before",
			cite(12, "Masa.", 100, "Smith v. Jones", citations.CaseNameParallel), citations.StatusSkippedNotWhitelisted, "", 0, ""},
		{"a name of one party is not enough",
			cite(12, "Masa.", 400, "In re Kahley", direct), citations.StatusSkippedNotWhitelisted, "", 0, ""},
		{"two reporters fit, so neither is taken",
			cite(12, "Mnss.", 500, "Ward v. Hill", direct), citations.StatusSkippedNotWhitelisted, "", 0, ""},
		{"a spelling near nothing",
			cite(12, "Wxyz.", 100, "Smith v. Jones", direct), citations.StatusSkippedNotWhitelisted, "", 0, ""},
		{"a listed spelling links as it always did",
			cite(12, "Mass.", 100, "Smith v. Jones", direct), citations.StatusLinkedCAP, citations.TierCAPDirect, 100, ""},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := linkCitation(&tt.c, tables)
			assert.Equal(t, tt.wantStatus, got.Status)
			assert.Equal(t, tt.wantTier, got.MatchTier)
			if tt.wantCAP != 0 {
				require.NotNil(t, got.CAPCaseID)
				assert.Equal(t, tt.wantCAP, *got.CAPCaseID)
				assert.Equal(t, "full", got.NameCheck)
			} else {
				assert.Nil(t, got.CAPCaseID)
			}
			if tt.wantER != "" {
				require.NotNil(t, got.ERCaseID)
				assert.Equal(t, tt.wantER, *got.ERCaseID)
			} else {
				assert.Nil(t, got.ERCaseID)
			}
		})
	}

	// Without the titles the index is not built, and nothing is read this way.
	plain := nearTables()
	plain.near = nil
	c := cite(12, "Masa.", 100, "Smith v. Jones", direct)
	assert.Equal(t, citations.StatusSkippedNotWhitelisted, linkCitation(&c, plain).Status)
}

func BenchmarkNearIndexCandidates(b *testing.B) {
	ix := nearTables().near
	for i := 0; i < b.N; i++ {
		ix.candidates("De G. Ms. & G.")
	}
}
