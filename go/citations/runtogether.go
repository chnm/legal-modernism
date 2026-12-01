package citations

import (
	"regexp"
	"strings"
)

// The detectors look for a volume, an abbreviation and a page with white
// space between them, and for a volume made of digits. The OCR often gives
// them neither (issue #484): it drops the space on one side of the
// abbreviation, "12Ves. jun. 361" and "Bos. and Pull.525", or reads the
// volume's "1" as the letter it resembles, "I Lev. 273" and "l Paige, 20".
// NormalizeRunTogether puts the space back and the digit back, so that the
// citation reaches the detectors in the form they match. Like
// NormalizeSeriesPrefix it is applied to the text before detection, after the
// OCR corrections, and Raw records the text as rewritten.

var (
	// A volume run into the abbreviation: one to three digits that begin a
	// word, then the start of an abbreviation, which is either a capital,
	// lower-case letters and a period ("12Ves.", "12Jur."), or two initials
	// ("4T. R.", "87S.W."). A single capital and a period is not enough: it
	// is as often the last digit of a page misread as a letter, "2 Salk. 56S.
	// Carth. 444", and parting it would make a volume of the page. Nor is
	// "2d" or "12A". The character before the digits is captured so that the
	// volume is not the tail of a longer number or of a word; RE2 has no
	// lookbehind.
	reGluedVolume = regexp.MustCompile(`(^|[^\pL\pN])(\d{1,3})([A-Z][a-z]+\.|[A-Z]\.\s?[A-Z]\.)`)

	// A page run into the abbreviation: a letter and a period, then one to
	// four digits that end a word. "Pull.525," and "S.W.99", but not "3.5",
	// whose period follows a digit.
	reGluedPage = regexp.MustCompile(`(\pL\.)(\d{1,4})([^\pL\pN]|$)`)

	// A volume the OCR read as letters: a token of one to three characters
	// drawn from the digits and the letters taken for "1", standing where a
	// volume stands: at the start of a word, before white space, a capital
	// that begins an abbreviation of up to 22 characters, and a page. Group 1
	// is the character before, 2 the token, 3 the rest.
	reLetterVolume = regexp.MustCompile(`(^|[^\pL\pN'])([0-9Iil]{1,3})(\s+[A-Z][\pL.&' ]{1,22}?[.,]?\s+\d{1,4})`)
)

// notAnAbbreviation are the words that follow a footnote's number at the head
// of the note, where the OCR runs the two together just as it does a volume
// and its reporter: "3Id. 1 Saund. 291", "2See 4 Cow. 12". Parting them would
// make the footnote's number a volume, of a citation that then swallows the
// volume of the real one after it.
var notAnAbbreviation = map[string]bool{
	"Id.": true, "Ib.": true, "Ibid.": true, "See": true, "See.": true, "Ante.": true,
	"Supra.": true, "Post.": true, "Cf.": true, "Vide.": true, "Vid.": true,
}

// NormalizeRunTogether rewrites the three run-together forms above. See the
// note at the top of this file.
func NormalizeRunTogether(text string) string {
	text = reGluedVolume.ReplaceAllStringFunc(text, func(m string) string {
		sub := reGluedVolume.FindStringSubmatch(m)
		if notAnAbbreviation[sub[3]] {
			return m
		}
		return sub[1] + sub[2] + " " + sub[3]
	})
	text = reGluedPage.ReplaceAllString(text, "${1} ${2}${3}")
	return fixLetterVolumes(text)
}

// fixLetterVolumes rewrites a volume the OCR read with a letter for a "1".
// Only two kinds of token are rewritten, because only they have one reading:
//
//   - "I", "l" or "i" alone is 1. (As a roman numeral "I" is 1 too.)
//   - a token of digits and those letters together, "2i", "I6", "II6", is the
//     number with each letter read as 1.
//
// A token of letters only and more than one of them is left alone: "II" is
// eleven to the OCR and two to a printer who numbers volumes in roman.
func fixLetterVolumes(text string) string {
	matches := reLetterVolume.FindAllStringSubmatchIndex(text, -1)
	if matches == nil {
		return text
	}
	var b strings.Builder
	last := 0
	for _, m := range matches {
		tok := text[m[4]:m[5]]
		digits, letters := 0, 0
		for i := 0; i < len(tok); i++ {
			if isASCIIDigit(tok[i]) {
				digits++
			} else {
				letters++
			}
		}
		if letters == 0 || (digits == 0 && letters > 1) {
			continue
		}
		b.WriteString(text[last:m[4]])
		for i := 0; i < len(tok); i++ {
			if isASCIIDigit(tok[i]) {
				b.WriteByte(tok[i])
			} else {
				b.WriteByte('1')
			}
		}
		last = m[5]
	}
	b.WriteString(text[last:])
	return b.String()
}
