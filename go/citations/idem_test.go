package citations

import (
	"testing"

	"github.com/lmullen/legal-modernism/go/sources"
	"github.com/stretchr/testify/assert"
)

func detectAll(t *testing.T, text string, finders ...Finder) []string {
	t.Helper()
	doc := sources.NewDoc("d1", text)
	kept, _ := DetectDocument(doc, finders, nil)
	var cites []string
	for _, c := range kept {
		cites = append(cites, c.CleanCite())
	}
	return cites
}

// TestResolveIdem covers issue #484: "Id." and "Ib." take the reporter of the
// citation before, and its volume when they have none of their own.
func TestResolveIdem(t *testing.T) {
	generic := []Finder{GenericDetector, IdemDetector{}}
	tests := []struct {
		name string
		text string
		want []string
	}{
		{"id. with a volume of its own",
			"State v. Smith, 5 Ired. 60; Montgomery v. United States, 15 id. 395.",
			[]string{"5 Ired. 60", "15 Ired. 395"}},
		{"Id. with no volume takes the volume too",
			"State v. Smith, 5 Ired. 60; Welch v. Scott, Id. 72.",
			[]string{"5 Ired. 60", "5 Ired. 72"}},
		{"ib. after an English report",
			"Bentham v. Haincourt, 2 Vern. 30; Warr v. Warr, ib. 213.",
			[]string{"2 Vern. 30", "2 Vern. 213"}},
		{"a chain of them",
			"5 Ired. 60; Id. 72; Id. 95; 7 id. 3.",
			[]string{"5 Ired. 60", "5 Ired. 72", "5 Ired. 95", "7 Ired. 3"}},
		{"Ibid. with a page marker",
			"Rex v. Cooke, 4 Dowl. 500; the note of the reporter, ibid. p. 524.",
			[]string{"4 Dowl. 500", "4 Dowl. 524"}},
		{"nothing before it: left for the whitelist to junk",
			"As to this, see Id. 72, where the point is discussed.",
			[]string{"Id. 72"}},
		{"too far from the citation before",
			"State v. Smith, 5 Ired. 60. " + longProse + " See Id. 72.",
			[]string{"5 Ired. 60", "Id. 72"}},
		{"an id. that cannot be resolved does not answer for the next",
			"See Id. 72; Id. 95.",
			[]string{"Id. 72", "Id. 95"}},
		{"a section, not a page",
			"Story, Eq. Jur. 5 Ired. 60; Id. § 1412.",
			[]string{"5 Ired. 60"}},
		{"a word that only ends in id",
			"5 Ired. 60; he said 72 times",
			[]string{"5 Ired. 60"}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			assert.ElementsMatch(t, tt.want, detectAll(t, tt.text, generic...))
		})
	}
}

// longProse is more than idemMaxGap bytes with no citation in it.
const longProse = "The court considered at length whether the plea was good in substance, and held, after a review of the authorities which need not be set out here, that it was not, the matter alleged being no answer to the declaration, and judgment was accordingly given for the plaintiff upon the demurrer with costs of suit to be taxed."

func TestIsIdem(t *testing.T) {
	for _, s := range []string{"Id.", "id.", "Ib.", "ib.", "Ibid.", "ibid", "Idem.", "Id.,"} {
		assert.True(t, isIdem(s), s)
	}
	for _, s := range []string{"Ired.", "Ind.", "Id. Ch.", "I. D."} {
		assert.False(t, isIdem(s), s)
	}
}
