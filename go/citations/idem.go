package citations

import (
	"regexp"
	"sort"
	"strconv"
	"strings"

	"github.com/google/uuid"
	"github.com/lmullen/legal-modernism/go/sources"
)

// "Id." and "Ib." stand for the reporter just cited: "5 Ired. 60; 15 id. 395"
// is 15 Iredell 395, and "Welch v. Scott, Id. 72" page 72 of the volume just
// cited (issue #484). The generic detector already finds the first form, and
// records it under the spelling "id.", which the whitelist junks: 438,000
// citations in the run of 2026-11. IdemDetector finds the second, which has
// no volume for the generic detector to start from, and ResolveIdem gives both
// the reporter, and the second the volume, of the citation before.

// idemSpellings are the spellings that stand for the citation before, without
// their period and in lower case.
var idemSpellings = map[string]bool{"id": true, "ib": true, "ibid": true, "idem": true, "ibidem": true}

// isIdem reports whether a reporter spelling is one of the idem forms.
func isIdem(abbr string) bool {
	return idemSpellings[strings.ToLower(strings.TrimRight(abbr, ".,; "))]
}

// reIdem finds an idem form followed by a page: "Id. 72", "ib. 213", "Ibid.
// p. 524". Group 1 is the character before, which must not be a letter or a
// digit: with a digit before it the form has a volume, and the generic
// detector has it. Group 2 is the spelling and group 3 the page.
var reIdem = regexp.MustCompile(`(^|[^\pL\pN.,]\s?)((?:Id|Ib|Ibid|Idem|Ibidem|id|ib|ibid|idem|ibidem)\.?),?\s+(?:pp?\.\s*)?(\d{1,4})`)

// IdemDetector finds "Id. 72": an idem form with a page and no volume. The
// citation it returns has the spelling as printed and no volume; ResolveIdem
// fills in both from the citation before, or the whitelist junks it.
type IdemDetector struct{}

// Detect finds the volume-less idem citations of a document.
func (IdemDetector) Detect(doc sources.Document) []*Citation {
	text := doc.Text()
	// Every match contains "d." or "b." or one of the two with a space or
	// comma after it; testing for the letters is enough to skip most pages.
	if !strings.Contains(text, "d") && !strings.Contains(text, "b") {
		return nil
	}
	var cites []*Citation
	for _, m := range reIdem.FindAllStringSubmatchIndex(text, -1) {
		start, end := m[4], m[1]
		// A volume before the form belongs to the generic detector.
		if before := strings.TrimRight(text[:start], " \t\n"); before != "" && isASCIIDigit(before[len(before)-1]) {
			continue
		}
		// The page is a number of its own (issue #366), and not an ordinal
		// (issue #370).
		if end < len(text) && isASCIIDigit(text[end]) {
			continue
		}
		if followsOrdinal(text, end) {
			continue
		}
		page, _ := strconv.Atoi(text[m[6]:m[7]])
		cites = append(cites, &Citation{
			ID:           uuid.New(),
			Source:       doc,
			Raw:          text[start:end],
			ReporterAbbr: text[m[4]:m[5]],
			Page:         page,
			Start:        start,
			End:          end,
		})
	}
	return cites
}

// idemMaxGap is how far back, in bytes, the citation an idem form stands for
// may end. Between the two there is a case name and perhaps a sentence; past
// that the form more likely answers to something the detectors did not find,
// a statute or a treatise.
const idemMaxGap = 300

// ResolveIdem gives every idem citation the reporter of the citation before
// it on the page, and its volume and year too when the idem form has no
// volume of its own. It works in place on a document's citations, after the
// shadows are removed. An idem form with nothing before it within idemMaxGap,
// or with only another unresolved idem form before it, is left as it was
// detected, for the whitelist to junk.
//
// Resolving them at all was decided on issue #498: it is wrong when the
// citation before was not detected and an earlier one is taken, and on the
// test pages Claude's readers agreed with 92% of the links it added.
func ResolveIdem(cites []*Citation) {
	ordered := make([]*Citation, len(cites))
	copy(ordered, cites)
	sort.SliceStable(ordered, func(i, j int) bool { return ordered[i].Start < ordered[j].Start })

	var ante *Citation // the last citation with a reporter of its own
	for _, c := range ordered {
		if !isIdem(c.ReporterAbbr) {
			ante = c
			continue
		}
		if ante == nil || c.Start-ante.End > idemMaxGap {
			ante = nil
			continue
		}
		c.ReporterAbbr = ante.ReporterAbbr
		if c.Volume == nil {
			c.Volume = ante.Volume
			c.Year = ante.Year
		}
		// A resolved form answers for the next: "5 Ired. 60; Id. 72; Id. 95".
		ante = c
	}
}
