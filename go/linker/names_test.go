package linker

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

// The printed names here are ones the detector read off pages of the
// treatises, and the recorded names what CAP or the English Reports hold for
// the case; each pair came up in the measurements on issue #479.
func TestCompareNames(t *testing.T) {
	tests := []struct {
		name     string
		printed  string
		recorded string
		want     NameMatch
	}{
		{"same name", "Smith v. Jones", "Smith v. Jones", NameFull},
		{"against for v.", "Wctherell v. Clerkson", "Wetherell against Clerkson", NameFull},
		{"versus, and a possessive", "Hayman v. Gerrard", "Hayman versus Gerrard", NameFull},
		{"recorded name carries capacities", "Godson v. Good", "Godson, Gent v Good, Administratrix of S Good", NameFull},
		{"and others", "Latham v. Rutley", "Latham and others against Rutley and others", NameFull},
		{"footnote mark before the name", "g(y) Latham v. Rutley", "Latham v Rutley", NameFull},
		{"an OCR letter in each party", "Ereeman v. Cooke", "Freeman and Another, Assignees of William Broadbent v Cooke", NameFull},
		{"two-for-one OCR reading", "Harnilton v. Srnith", "Hamilton v. Smith", NameFull},
		{"final e", "The King v. Cook", "The king against Cooke", NameFull},
		{"the Crown, three ways", "R. v. Cooke", "Rex v Cooke", NameFull},
		{"the Crown against the King", "Rex v. Cooke", "The King against Cooke", NameFull},
		{"parties reversed in error", "Selby v. Bardons", "Bardons v Selby", NameFull},
		{"one misread letter in a short name", "Commonwealth v. Iunt", "Commonwealth v. Hunt", NameFull},
		{"an abbreviation the report spells out", "St. Louis Ins. Co. v. St. Louis R. Co.", "Insurance Co. v. Railroad Co.", NamePartial},
		{"lessor of the plaintiff", "Dillon v. Doe", "Dillon v Doe Dem Parker", NameFull},
		{"a letter more in a short name", "Territory v. Eddie", "Territory v. Edie", NameFull},
		{"the kind of company for its name", "Railroad Company v. Elliott", "Cleveland, Columbus & Cincinnati Railroad v. Elliott", NameFull},

		{"one party lost to the OCR", "added v. Robertson", "Brunskill against Robertson, Esquire", NamePartial},
		{"same plaintiff, other defendant", "Smith v. Jones", "Smith v. Brown", NamePartial},
		{"two Smiths need two Smiths", "Smith v. Smith", "Smith v. Brown", NamePartial},

		{"one-party name", "In re Kahley", "In re Kahley", NameSingle},
		{"a case by its name", "Pigot's Case", "Henry Pigot's Case", NameSingle},
		{"one-party name against two", "Ex parte Wray", "Wray v. Hall", NameSingle},

		{"another case", "Chapman v. Pickersgill", "Marriot versus Lister", NameMismatch},
		{"another case of the Crown's", "Rex v. Cooke", "Rex v Mashiter", NameMismatch},
		{"a prosecution against a suit", "Rex v. Cooke", "Smith v. Jones", NameMismatch},
		{"another named case", "Manser's Case", "Goddard v Denton", NameMismatch},
		{"Hall is not Hill", "Hall v. Marsh", "Hill v. Stone", NameMismatch},

		{"no printed name", "", "Smith v. Jones", NameUnknown},
		{"no recorded name", "Smith v. Jones", "", NameUnknown},
		{"a citation taken for a name", "Ld. Ray. 63. (1)", "Plasket v Beeby", NameUnknown},
		{"a bare word is not held against a link", "Coventry", "Earl of Clanrickard v Sidney", NameUnknown},
		{"only a class word", "Rex", "Rex v Cooke", NameUnknown},
		{"garbled past recognition, but faintly alike", "Sipars v. Sndl", "Spears v. Snell", NameUnknown},
		{"garbled, one party faintly alike", "ol)lInsonI v. Ilurley", "Robinson v. Hurley", NameUnknown},
		{"two edits in a short name", "Fedows v. Fedows", "Fellows v. Fellows", NameUnknown},
		{"anonymous", "Anon.", "Anonymous", NameUnknown},
		{"no proper word to disagree with", "United States v. Railway Co.", "United States v. Missouri, K. & T. Ry. Co.", NameUnknown},
		{"a kind of company against a proper name", "Railway Co. v. Tomlinson", "Southwestern Telegraph & Telephone Co. v. Andrews", NameMismatch},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := compareNames(parseName(tt.printed), parseName(tt.recorded))
			assert.Equal(t, tt.want.String(), got.String(), "%q against %q", tt.printed, tt.recorded)
		})
	}
}

func TestTermHeading(t *testing.T) {
	for name, want := range map[string]bool{
		"Pasch quarto & quinto Ph & Mar":                  true,
		"Hill Anno tertio Elizabethæ":                     true,
		"P vicesimo octavo Henrici octavi":                true,
		"Anno primo Regis Henrici Septimi":                true,
		"Paschæ Anno secundo Eliz":                        true,
		"Elizabeth Primo against Henrici":                 false,
		"Stowel v Lord Zouch":                             false,
		"Margaret Thorne que fuit le femme N Thorne":      false,
		"The Record of Sir Thomas Wroth's Case":           false,
		"Mich tertio & quarto Ph & Mar":                   true,
		"Informacon fuit exhibit evers Pulliaon Alderman": false,
		"Anno Domini":                                     false,
	} {
		assert.Equal(t, want, termHeading(name), name)
	}
}

func TestParseName(t *testing.T) {
	tests := []struct {
		name string
		in   string
		want parties
	}{
		{"two parties", "Smith v. Jones", parties{a: []string{"smith"}, b: []string{"jones"}}},
		{"against", "Chawner against Whaley", parties{a: []string{"chawner"}, b: []string{"whaley"}}},
		{"initials and noise dropped", "J. H. Brown & Co. v. Grinnan", parties{a: []string{"brown"}, b: []string{"grinnan"}}},
		{"possessive", "Pigot's Case", parties{a: []string{"pigot"}, formal: true}},
		{"apostrophe inside a name", "Purcell v. M'Namara", parties{a: []string{"purcell"}, b: []string{"mnamara"}}},
		{"in re", "In re Kahley", parties{a: []string{"kahley"}, formal: true}},
		{"the Crown", "R. v. Crowther", parties{a: []string{"#crown"}, b: []string{"crowther"}}},
		{"the King", "The King against Crowther", parties{a: []string{"#crown"}, b: []string{"crowther"}}},
		{"the United States", "U. S. v. Clark", parties{a: []string{"#us"}, b: []string{"clark"}}},
		{"a State", "State v. Brinte", parties{a: []string{"#state"}, b: []string{"brinte"}}},
		{"first party lost", "v. Hoover", parties{a: []string{"hoover"}, formal: true}},
		{"a party too short to compare", "Debenham v. Ox", parties{a: []string{"debenham"}, formal: true}},
		{"a digit makes it no name", "Plead. 59.", parties{}},
		{"empty", "", parties{}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			assert.Equal(t, tt.want, parseName(tt.in))
		})
	}
}

func TestSameWord(t *testing.T) {
	same := [][2]string{
		{"smith", "smith"}, {"cook", "cooke"}, {"stevens", "steven"}, {"wctherell", "wetherell"},
		{"ereeman", "freeman"}, {"pllkington", "pilkington"}, {"ins", "insurance"},
		{"iunt", "hunt"}, {"harnilton", "hamilton"}, {"brown", "crown"},
	}
	for _, p := range same {
		assert.True(t, sameWord(p[0], p[1]), "%s ~ %s", p[0], p[1])
		assert.True(t, sameWord(p[1], p[0]), "%s ~ %s", p[1], p[0])
	}
	different := [][2]string{
		{"hall", "hill"}, {"hall", "hull"}, {"smith", "jones"}, {"fedows", "fellows"},
		{"#crown", "crown"}, {"lee", "lea"}, {"sipars", "spears"}, {"marriot", "chapman"},
	}
	for _, p := range different {
		assert.False(t, sameWord(p[0], p[1]), "%s !~ %s", p[0], p[1])
	}
}

func TestEditDistance(t *testing.T) {
	assert.Equal(t, 0, editDistance("smith", "smith", 2))
	assert.Equal(t, 1, editDistance("smith", "smyth", 2))
	assert.Equal(t, 1, editDistance("smith", "simth", 2), "a transposition is one edit")
	assert.Equal(t, 2, editDistance("fedow", "fellow", 2))
	assert.Greater(t, editDistance("smith", "jones", 2), 2)
}

func TestLCS(t *testing.T) {
	assert.Equal(t, 5, lcs("ilurley", "hurley"))
	assert.Equal(t, 0, lcs("abc", "xyz"))
	assert.Equal(t, 3, lcs("abc", "abc"))
}
