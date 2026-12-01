package citations

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

// TestDetector_SingleVolumeAfterVersus covers issue #484: a single-volume
// spelling that follows a versus is the defendant, not a reporter, whether or
// not the citation after it was detected.
func TestDetector_SingleVolumeAfterVersus(t *testing.T) {
	bell := NewSingleVolDetector("Bell CC", "Bell")
	peck := NewSingleVolDetector("Peck", "Peck")
	tests := []struct {
		name string
		f    Finder
		text string
		want []string
	}{
		{"the defendant before an undetected citation", bell, "Swire v. Bell, 5 T. It. 371.", nil},
		{"vs.", bell, "Hoffman vs. Bell, 6I Pa. State, 444.", nil},
		{"against", bell, "The King against Bell, 6 in the term", nil},
		{"the OCR's r. for v.", bell, "Coryell r. Bell, 16 years after", nil},
		{"a defendant that is a reporter's whole name", peck, "Fletcher v. Peck, 6 Cranch", nil},
		{"the reporter itself", bell, "See Bell, 5, and the cases there cited.", []string{"Bell 5"}},
		{"the reporter after a case name", bell, "Rex v. Smith, Bell, 5.", []string{"Bell 5"}},
		{"the reporter at the start", bell, "Bell 12 is to the same effect.", []string{"Bell 12"}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			assert.Equal(t, tt.want, cleanCites(tt.f, tt.text))
		})
	}

	// A generic citation after a versus is untouched: only a spelling with no
	// volume can be a name.
	assert.Equal(t, []string{"5 T. R. 371"}, cleanCites(GenericDetector, "Swire v. Bell, 5 T. R. 371."))
}

// TestYearDetector_YearBeforeTheSeriesWithoutAVolume covers issue #484: a
// year from before the reporter was cited by year, with no volume after it,
// is a chapter of that year's session laws.
func TestYearDetector_YearBeforeTheSeriesWithoutAVolume(t *testing.T) {
	d := NewYearDetector("L.R.Ch.", "Ch.")
	d.CitedFrom = 1891

	assert.Nil(t, cleanCites(d, "Laws of 1849, Ch. 373, as amended"), "a session law")
	assert.Nil(t, cleanCites(d, "L. 1870, ch. 151"), "the spelling is matched by case anyway")
	assert.Equal(t, []string{"[1895] Ch. 373"}, cleanCites(d, "In re Smith, [1895] Ch. 373"), "the series cited by year, in a year of one volume")
	assert.Equal(t, []string{"[1889] 14 Ch. 337"}, cleanCites(d, "(1889) 14 Ch. 337"), "an earlier year on a citation by volume is decoration, and kept")

	// A detector that does not know when its reporter began keeps everything,
	// as before.
	plain := NewYearDetector("L.R.Ch.", "Ch.")
	assert.Equal(t, []string{"[1849] Ch. 373"}, cleanCites(plain, "Laws of 1849, Ch. 373"))
}
