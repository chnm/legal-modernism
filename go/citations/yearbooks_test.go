package citations

import (
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"

	"github.com/lmullen/legal-modernism/go/sources"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestNormalizeYearBooks(t *testing.T) {
	tests := map[string]struct{ in, want string }{
		// The forms a year book is cited in.
		"arabic reign":           {"(k) 10 Hen. 6, 7. (l)", "(k) 10 Y.B. Hen. VI 7. (l)"},
		"roman reign":            {"See 10 Hen. VI. 16.", "See 10 Y.B. Hen. VI 16."},
		"with the plea":          {"10 Hen. 6, 7, pl. 21", "10 Y.B. Hen. VI 7, pl. 21"},
		"initial for the king":   {"per Strange, 7 H. 6. 15.", "per Strange, 7 Y.B. Hen. VI 15."},
		"Edward by initial":      {"See 10 E. 3, 23; ibid. 25", "See 10 Y.B. Edw. III 23; ibid. 25"},
		"no space after a comma": {"40 E. 3,20.", "40 Y.B. Edw. III 20."},
		"Ed.":                    {"2 Ed. 4, 8", "2 Y.B. Edw. IV 8"},
		"Edw. and a roman":       {"2 Edw. IV. 8, for an example", "2 Y.B. Edw. IV 8, for an example"},
		"Maynard's page":         {"18 E. 2, 614, where", "18 Y.B. Edw. II 614, where"},
		"Rolls Series page":      {"Y. B. 30 Edw. I. 282;", "30 Y.B. Edw. I 282;"},
		"a pair of years":        {"14 & 15 Edw. 3, 308;", "14 & 15 Y.B. Edw. III 308;"},
		"folio marker":           {"Yearb. 11 Edw. 4, fol. 4;", "11 Y.B. Edw. IV 4;"},
		"page marker":            {"the Year-book, 7 Hen. 6. p. 29.-Le", "the 7 Y.B. Hen. VI 29.-Le"},
		"folio side":             {"24 E. 3, 75 b", "24 Y.B. Edw. III 75 b"},
		"folio side run in":      {"2 Hen. 4, 5b, that", "2 Y.B. Hen. IV 5b, that"},
		"ordinal year":           {"in the 7th Edw. 2, 213, 226", "in the 7 Y.B. Edw. II 213, 226"},
		"Richard III":            {"(Year-Book, 2 Rich. III., 8).", "(2 Y.B. Ric. III 8)."},
		"Henry VIII":             {"and 27 Hen. 8, 25 a, where", "and 27 Y.B. Hen. VIII 25 a, where"},
		"the readeption":         {"M. 49 Hen. 6, 12.", "49 Y.B. Hen. VI 12."},
		"two in a row":           {"8 Ed. 4, 3; 5 Hen. 7, 5;", "8 Y.B. Edw. IV 3; 5 Y.B. Hen. VII 5;"},
		"line break":             {"36 Hen. 6,\n\t\t\t18", "36 Y.B. Hen. VI 18"},

		// The label and the term are taken into the citation.
		"Y. B.":             {"3, Y. B. 19 Hen. VI. 31, pl. 59", "3, 19 Y.B. Hen. VI 31, pl. 59"},
		"Year Book":         {"See Year Book, 39 Henry VI. 26.", "See 39 Y.B. Hen. VI 26."},
		"label and term":    {"Y. B. Mich. 39 Hen. VI. 26", "39 Y.B. Hen. VI 26"},
		"term alone":        {"Mich. 39 Hen. VI. 26", "39 Y.B. Hen. VI 26"},
		"term by initial":   {"T. 4 E. 4. fo. 31.", "4 Y.B. Edw. IV 31."},
		"term in the reign": {"Hil. Term, 14 Hen. 4, 1.", "Hil. Term, 14 Y.B. Hen. IV 1."},

		// What the OCR makes of the reign.
		"lien for Hen":   {"C. J, 21 lien. VII. 28, pi. i", "C. J, 21 Y.B. Hen. VII 28, pi. i"},
		"Ilen for Hen":   {"in 12 Ilen. 8, fol. 4, where", "in 12 Y.B. Hen. VIII 4, where"},
		"Ill for III":    {"3 Edw. Ill. 29:", "3 Y.B. Edw. III 29:"},
		"lV for IV":      {"9 Edw. lV. 2 A, pl. 4", "9 Y.B. Edw. IV 2 A, pl. 4"},
		"1V for IV":      {"2 Edw. 1V. 8. for", "2 Y.B. Edw. IV 8. for"},
		"HI for III":     {"40 Ed. HI. 23.", "40 Y.B. Edw. III 23."},
		"comma for stop": {"21 Hen, 6. 12.", "21 Y.B. Hen. VI 12."},

		// A king's name in full, pointed like a citation.
		"full name, pointed":       {"see 5 Henry VII, 10 a., pl. 2", "see 5 Y.B. Hen. VII 10 a., pl. 2"},
		"full name in a list":      {"7 Henry VII. 9; 13 Henry VIII. 12;", "7 Y.B. Hen. VII 9; 13 Y.B. Hen. VIII 12;"},
		"full name in a table":     {"Thirsk 23 Edward 1 24 Edward 1", "Thirsk 23 Edward 1 24 Edward 1"},
		"full name in a history":   {"custos of the castle of York, in 1 Edward II. 7 CRESSINGHAM", "custos of the castle of York, in 1 Edward II. 7 CRESSINGHAM"},
		"full name and a footnote": {"she died 10 Henry VI. 5 Daughter of John", "she died 10 Henry VI. 5 Daughter of John"},

		// Statutes.
		"chapter":                {"10 Hen. 6, c. 7", "10 Hen. 6, c. 7"},
		"cap.":                   {"3 Edw. I., cap. 29", "3 Edw. I., cap. 29"},
		"statute and chapter":    {"36 Edw. 3, st. 1, c. 15", "36 Edw. 3, st. 1, c. 15"},
		"Westminster II":         {"13 Edw. 1, 24", "13 Edw. 1, 24"},
		"Statute of Wills":       {"32 Hen. 8, 1", "32 Hen. 8, 1"},
		"Henry III":              {"52 Hen. 3, 23", "52 Hen. 3, 23"},
		"named before":           {"by the statute de malefactoribus in parcis, 21 Edw. I 8", "by the statute de malefactoribus in parcis, 21 Edw. I 8"},
		"named in brackets":      {"but by the statute (24 Hen. VIII. 12) to all", "but by the statute (24 Hen. VIII. 12) to all"},
		"st. before":             {"By the st. 27 Ed. 3. 2. aliens", "By the st. 27 Ed. 3. 2. aliens"},
		"st. and a list":         {"upon the st. 13 R. 2. 5. and. 2 H. 4. 11. for suing", "upon the st. 13 R. 2. 5. and. 2 H. 4. 11. for suing"},
		"long s":                 {"by the ftat. 2 H. 4. 11.", "by the ftat. 2 H. 4. 11."},
		"statute a sentence ago": {"devising under the statutes. As to the infant, see 37 Hen. 6. 5.", "devising under the statutes. As to the infant, see 37 Y.B. Hen. VI 5."},
		"a section after":        {"27 Hen. 8, 10, s. 1", "27 Hen. 8, 10, s. 1"},
		"session of parliament":  {"and in 12 & 13 Edw. IV., 1-172, provision", "and in 12 & 13 Edw. IV., 1-172, provision"},

		// Dates, rolls and lists of regnal years.
		"year of grace after":  {"14th February, 2 Hen. VI. 1424.", "14th February, 2 Hen. VI. 1424."},
		"year of grace before": {"May 8, 1360, 34 Edw. III. 7. Soon", "May 8, 1360, 34 Edw. III. 7. Soon"},
		"a day before":         {"dated 18th August, 5 Hen. IV. 14", "dated 18th August, 5 Hen. IV. 14"},
		"a roll":               {"Rot. Parl. 15 Rich. II. 29;", "Rot. Parl. 15 Rich. II. 29;"},
		"anno":                 {"fol. 7, anno 24 Edw. III. 159;", "fol. 7, anno 24 Edw. III. 159;"},
		"the next regnal year": {"3 Hen. 7, 10 Hen. 7", "3 Hen. 7, 10 Hen. 7"},
		"a pair of statutes":   {"21 Hen. 8, 34 and 35 Hen. 8", "21 Hen. 8, 34 and 35 Hen. 8"},
		"another reign after":  {"10 Hen. 6, 30 & 31 Vict. c. 102", "10 Hen. 6, 30 & 31 Vict. c. 102"},
		"a footnote's number":  {"22 Edw. IV. 3 3 Henry VII., c. 1.", "22 Edw. IV. 3 3 Henry VII., c. 1."},
		"the next volume":      {"Corone. 399. 8 Ed. II. 4 Inst. 140.", "Corone. 399. 8 Ed. II. 4 Inst. 140."},
		"a case name after":    {"see 2 Hen. IV. 20 Taylor v. Needham, 2 Taunt. 281.", "see 2 Y.B. Hen. IV 20 Taylor v. Needham, 2 Taunt. 281."},
		"a count of volumes":   {"from 1 Edw. III. to 46 Edw. III. 5 vols.", "from 1 Edw. III. to 46 Edw. III. 5 vols."},

		// Not a regnal year at all.
		"plea alone":            {"8 Edw. 3, pl. 20.", "8 Edw. 3, pl. 20."},
		"no folio":              {"in the 32 Hen. 8, the condition", "in the 32 Hen. 8, the condition"},
		"year inside a number":  {"110 Hen. 6, 7", "110 Hen. 6, 7"},
		"folio inside a number": {"21 Edw. III., 1347; his first", "21 Edw. III., 1347; his first"},
		"no such king":          {"2 R. 4. 482", "2 R. 4. 482"},
		"a year past the reign": {"24 Edw. II., fol. 24", "24 Edw. II., fol. 24"},
		"a folio past the book": {"8 Hen. 6, 328", "8 Hen. 6, 328"},
		"Henry Blackstone":      {"2 H. Bl. 530", "2 H. Bl. 530"},
		"Rhode Island":          {"17 R. I. 199", "17 R. I. 199"},
		"initial without stop":  {"3 H 6 4", "3 H 6 4"},
		"nothing to do":         {"The rule in 123 Cal. 185 was different.", "The rule in 123 Cal. 185 was different."},
	}
	for name, tt := range tests {
		t.Run(name, func(t *testing.T) {
			assert.Equal(t, tt.want, NormalizeYearBooks(tt.in))
		})
	}
}

// TestNormalizeYearBooks_Reigns checks that every reign is rewritten under its
// own reporter, and only for the years its year books cover.
func TestNormalizeYearBooks_Reigns(t *testing.T) {
	tests := []struct {
		in       string
		standard string
		from, to int
	}{
		{"Edw. I.", "Y.B. Edw. I", 20, 35},
		{"Edw. 2,", "Y.B. Edw. II", 1, 19},
		{"E. 3.", "Y.B. Edw. III", 1, 50},
		{"Ric. II.", "Y.B. Ric. II", 1, 22},
		{"H. 4.", "Y.B. Hen. IV", 1, 14},
		{"Hen. V.", "Y.B. Hen. V", 1, 10},
		{"Hen. 6,", "Y.B. Hen. VI", 1, 49},
		{"Ed. IV.", "Y.B. Edw. IV", 1, 22},
		{"Edw. V.", "Y.B. Edw. V", 1, 1},
		{"R. 3.", "Y.B. Ric. III", 1, 2},
		{"Hen. VII.", "Y.B. Hen. VII", 1, 21},
		{"H. 8.", "Y.B. Hen. VIII", 12, 27},
	}
	seen := map[string]bool{}
	for _, tt := range tests {
		t.Run(tt.standard, func(t *testing.T) {
			assert.Equal(t, strconv.Itoa(tt.from)+" "+tt.standard+" 5", NormalizeYearBooks(strconv.Itoa(tt.from)+" "+tt.in+" 5"))
			assert.Equal(t, strconv.Itoa(tt.to)+" "+tt.standard+" 5", NormalizeYearBooks(strconv.Itoa(tt.to)+" "+tt.in+" 5"))
			past := strconv.Itoa(tt.to+1) + " " + tt.in + " 5"
			assert.Equal(t, past, NormalizeYearBooks(past), "a year after the reign's year books")
			if tt.from > 1 {
				before := strconv.Itoa(tt.from-1) + " " + tt.in + " 5"
				assert.Equal(t, before, NormalizeYearBooks(before), "a year before the reign's year books")
			}
		})
		seen[tt.standard] = true
	}
	for _, standard := range YearBookReporters() {
		assert.True(t, seen[standard], "%s is not tested", standard)
	}
}

// TestDetectDocument_YearBooks follows the rewrite through detection: the
// citation is recorded with the regnal year as its volume, the reign's year
// books as its reporter and the folio as its page, the statute beside it is
// read as it always was, and "ibid." takes the year book before it.
func TestDetectDocument_YearBooks(t *testing.T) {
	text := "(k) 1 Ed. 2. 14. (l) Ibid. 8. (m) 40 Ed. 3, 45; and see the statute 32 Hen. 8, c. 30, " +
		"and Doe v. Roe, 2 Burr. 1190. (n) 50 Buck. (o) 10 Hen. VI. 16. Y. B. Mich. 39 Hen. VI. 26, pl. 5."
	doc := sources.NewDoc("test", text)
	kept, _ := DetectDocument(doc, []Finder{GenericDetector, GenericOCRDigitDetector, IdemDetector{}}, nil)

	type key struct {
		volume int
		abbr   string
		page   int
	}
	found := map[key]*Citation{}
	for _, c := range kept {
		v := 0
		if c.Volume != nil {
			v = *c.Volume
		}
		found[key{v, c.ReporterAbbr, c.Page}] = c
	}
	require.Contains(t, found, key{1, "Y.B. Edw. II", 14})
	assert.Equal(t, "1 Y.B. Edw. II 14", found[key{1, "Y.B. Edw. II", 14}].Raw, "raw is the text as rewritten")
	assert.Contains(t, found, key{1, "Y.B. Edw. II", 8}, "ibid. takes the year book before it")
	assert.Contains(t, found, key{40, "Y.B. Edw. III", 45})
	assert.Contains(t, found, key{32, "Hen.", 8}, "a statute is read as it was, and the whitelist skips it")
	assert.Contains(t, found, key{2, "Burr.", 1190})
	assert.Contains(t, found, key{10, "Y.B. Hen. VI", 16}, "a year book is not dropped for beginning inside the reading before it")
	assert.Contains(t, found, key{39, "Y.B. Hen. VI", 26}, "the label and the term are taken into the citation")
	for k := range found {
		assert.NotEqual(t, "Ed.", k.abbr, "the reign must not be read as the page")
		assert.NotEqual(t, "Hen. VI.", k.abbr, "the reign must not be left in a statute's spelling")
		assert.NotEqual(t, "Y. B.", k.abbr, "the label must not be read as a reporter")
	}
}

// TestDetect_YearBookReporters checks that the generic detector reads the
// spelling the rewrite writes for every reign, with nothing in it taken for a
// case name or a versus.
func TestDetect_YearBookReporters(t *testing.T) {
	for _, standard := range YearBookReporters() {
		t.Run(standard, func(t *testing.T) {
			doc := sources.NewDoc("test", "See 12 "+standard+" 34, pl. 5.")
			cites := GenericDetector.Detect(doc)
			require.Len(t, cites, 1)
			assert.Equal(t, 12, *cites[0].Volume)
			assert.Equal(t, standard, cites[0].ReporterAbbr)
			assert.Equal(t, 34, cites[0].Page)
			assert.True(t, isYearBook(cites[0].ReporterAbbr))
		})
	}
}

// TestYearBookReporters_Seeded checks that the migration of issue #526 lists
// every reporter the rewrite writes a citation under, as a spelling of the
// whitelist: a spelling the whitelist lacks is skipped at link time.
func TestYearBookReporters_Seeded(t *testing.T) {
	files, err := filepath.Glob("../../db/migrations/*_year-book-reigns.sql")
	require.NoError(t, err)
	require.Len(t, files, 1)
	sql, err := os.ReadFile(files[0])
	require.NoError(t, err)
	up, _, _ := strings.Cut(string(sql), "-- migrate:down")
	_, spellings, found := strings.Cut(up, "INSERT INTO legalhist.whitelist")
	require.True(t, found)
	for _, standard := range YearBookReporters() {
		assert.Contains(t, spellings, "'"+standard+"'", "%s is not in the whitelist", standard)
	}
}
