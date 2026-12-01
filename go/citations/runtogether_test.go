package citations

import (
	"testing"

	"github.com/lmullen/legal-modernism/go/sources"
	"github.com/stretchr/testify/assert"
)

// TestNormalizeRunTogether covers issue #484: the forms the OCR runs together
// or reads a letter into are put back, and what only looks like them is left
// alone. Every positive case is from a page Claude read.
func TestNormalizeRunTogether(t *testing.T) {
	tests := []struct {
		name string
		in   string
		want string
	}{
		{"volume run into a reporter", "see 12Ves. jun. 361.", "see 12 Ves. jun. 361."},
		{"volume run into two initials", "Smith v. Jones, 4T. R. 353", "Smith v. Jones, 4 T. R. 353"},
		{"volume and page both run in", "Doe v. Roe, 87S.W.99, and", "Doe v. Roe, 87 S.W. 99, and"},
		{"page run into a reporter", "Carey v. Walter, 1 Bos. and Pull.525.", "Carey v. Walter, 1 Bos. and Pull. 525."},
		{"a capital I for the volume", "Wells v. Wells, I Lev. 273", "Wells v. Wells, 1 Lev. 273"},
		{"a small L for the volume", "see l Paige, 20;", "see 1 Paige, 20;"},
		{"a small I for the volume", "Bootle v. Blundell, i Meriv. 193", "Bootle v. Blundell, 1 Meriv. 193"},
		{"a letter inside the volume", "Co. v. Birnbaum, II6 Pa. 565.", "Co. v. Birnbaum, 116 Pa. 565."},
		{"a letter ending the volume", "see 2i T. L. R. 48", "see 21 T. L. R. 48"},
		{"a letter volume and a long reporter", "Carey v. Walter, I Bos. & Pul. 525", "Carey v. Walter, 1 Bos. & Pul. 525"},

		{"a page ending in a misread digit is not a volume", "2 Salk. 56S. Carth. 444.", "2 Salk. 56S. Carth. 444."},
		{"a footnote number run into Id.", "117. 3Id. 1 Saund. 291", "117. 3Id. 1 Saund. 291"},
		{"an ordinal", "the 2d Mass. 45 edition", "the 2d Mass. 45 edition"},
		{"two capital I's may be a roman two", "see II Kent, 34", "see II Kent, 34"},
		{"a decimal", "paid 3.5 per cent", "paid 3.5 per cent"},
		{"the pronoun before a lower-case word", "I think 5 cases", "I think 5 cases"},
		{"an ordinary citation", "see 12 Mass. 345.", "see 12 Mass. 345."},
		{"a volume that is the tail of a word", "No12Ves. 3", "No12Ves. 3"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			assert.Equal(t, tt.want, NormalizeRunTogether(tt.in))
		})
	}
}

// The rewritten text reaches the detectors: the citations are found, and
// recorded with the text as rewritten.
func TestDetectDocument_RunTogether(t *testing.T) {
	doc := sources.NewDoc("d1", "Kingdom v. Cox, 12Jur. 336; Wells v. Wells, I Lev. 273; Carey v. Walter, 1 Bos. and Pull.525.")
	kept, _ := DetectDocument(doc, []Finder{GenericDetector}, nil)
	var cites []string
	for _, c := range kept {
		cites = append(cites, c.CleanCite())
	}
	assert.ElementsMatch(t, []string{"12 Jur. 336", "1 Lev. 273", "1 Bos. and Pull. 525"}, cites)
}
