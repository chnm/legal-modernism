package citations

import (
	"regexp"
	"strconv"
	"strings"
)

// The year books are cited by regnal year, reign and folio: "10 Hen. 6, 7",
// "Mich. 39 Hen. VI. 26", "M. 3 H. 6. 4, pl. 12" (issue #526). To the
// detectors that is a volume, the spelling "Hen." and the page 6, or the
// spelling "Hen. VI." and the page 26, and the whitelist reads both spellings
// as a statute of the reign, which is what "10 Hen. 6, c. 7" is.
// NormalizeYearBooks rewrites a year-book citation as "10 Y.B. Hen. VI 7": the
// reign joins the reporter, whose spelling is then a row of
// legalhist.reporters, and the folio is the page. A case of the year books is
// keyed by exactly that, "{regnal year} Y.B. {reign} {folio}". Like
// NormalizeSeriesPrefix it is applied to the text before detection, and Raw
// records the text as rewritten.

// yearBookReign is a reign whose terms the printed year books report.
type yearBookReign struct {
	standard string // the row of legalhist.reporters
	from, to int    // the regnal years the year books of the reign cover
	maxFolio int    // the highest folio or page a citation of them can have
}

// The reigns, keyed by the king and his number. The years are those of the
// printed year books, and they are what tells a year book from much else: no
// year book is of 13 Edw. I, whose citations are the Statute of Westminster
// II, or of 32 Hen. VIII, the Statute of Wills. Henry III has none at all.
// Edward I's are the Rolls Series volumes, 20 to 35 Edw. I, and Henry VIII's
// end at 27 Hen. VIII. The year 49 Hen. VI is the readeption of 1470.
//
// The black-letter year books are foliated term by term, and no term runs to
// two hundred folios. Edward I's and part of Edward III's are cited by the
// page of the Rolls Series volume, and Edward II's by the page of Maynard's
// edition, which has nearly seven hundred.
var yearBookReigns = map[string]yearBookReign{
	"Edw 1": {"Y.B. Edw. I", 20, 35, 699},
	"Edw 2": {"Y.B. Edw. II", 1, 19, 699},
	"Edw 3": {"Y.B. Edw. III", 1, 50, 699},
	"Ric 2": {"Y.B. Ric. II", 1, 22, 199},
	"Hen 4": {"Y.B. Hen. IV", 1, 14, 199},
	"Hen 5": {"Y.B. Hen. V", 1, 10, 199},
	"Hen 6": {"Y.B. Hen. VI", 1, 49, 199},
	"Edw 4": {"Y.B. Edw. IV", 1, 22, 199},
	"Edw 5": {"Y.B. Edw. V", 1, 1, 199},
	"Ric 3": {"Y.B. Ric. III", 1, 2, 199},
	"Hen 7": {"Y.B. Hen. VII", 1, 21, 199},
	"Hen 8": {"Y.B. Hen. VIII", 12, 27, 199},
}

// YearBookReporters are the rows of legalhist.reporters the rewrite writes a
// citation under, for the test that every one of them is seeded.
func YearBookReporters() []string {
	var out []string
	for _, r := range yearBookReigns {
		out = append(out, r.standard)
	}
	return out
}

// reYearBook finds a regnal year, a reign and a number after it:
//
//	1  the regnal year, which may be an ordinal ("7th Edw. 2, 213")
//	2  the king: Hen., Henry, H., Edw., Ed., Edward, E., Ric., Rich.,
//	   Richard, R., and "lien.", "Ilen." and "llen.", which the OCR makes
//	   of "Hen."
//	3  his number, in arabic or in roman as the OCR reads it ("Ill", "VIll",
//	   "1V", "HI")
//	4  the folio, after an optional "fo.", "fol.", "f." or "p."
//
// A single initial needs its period. Whatever stands between the reign and
// the number other than points and a folio marker ends the match, so that
// "10 Hen. 6, c. 7" and "36 Edw. 3, st. 1, c. 15" are not found at all, and
// neither is a citation by the plea alone, "8 Edw. 3, pl. 20".
var reYearBook = regexp.MustCompile(
	`(\d{1,2})(?:st|nd|rd|th|d)?\s+` +
		`((?:H|li|Il|II|ll|l)en(?:ry)?[.,]{0,2}|H\.|Edw(?:ard)?[.,]{0,2}|Ed[.,]{0,2}|E\.|Ric(?:h(?:ard)?)?[.,]{0,2}|R\.)` +
		`\s*([1-8]|[IVl1H]{2,4}|[IV])\b` +
		`[.,;:]*\s*(?:(?:fo|fol|f|p|pag)\.\s*)?` +
		`(\d{1,3})`)

// reYearBookLabel matches text that ends by calling what follows a year book,
// with the term the case was heard in or without it: "Year-book, ", "Y. B.
// Mich. ", "Yearb. ", and a term alone, "Mich. ", "M. ", "T. ". The label and
// the term are taken into the rewritten citation, because left in front of it
// they would be read with the regnal year as a citation of their own, "3, Y.
// B. 10", which then hides the real one (see RemoveShadows).
var reYearBookLabel = regexp.MustCompile(
	`(?:^|[^\pL\pN])((?:(?:Year|Yeare?)[- ]?[Bb]ooks?|Y\.\s?B\.|Yearb\.|Yr\.\s?Bk\.)[,.]?\s*(?:of\s+)?(?:\(?` + yearBookTerm + `\)?[,.]?\s*)?|` + yearBookTerm + `[,.]?\s*)$`)

// yearBookTerm is one of the four law terms, as the year books are cited by
// them: Michaelmas, Hilary, Easter (Pasch.) and Trinity.
const yearBookTerm = `(?:Mich(?:aelmas)?\.?|Hil(?:l|ary)?\.?|Pasch(?:\.|e)?|Pas\.|Trin(?:ity)?\.?|Tr\.|M\.|H\.|P\.|T\.)`

// reNotYearBookBefore matches text that ends by saying the regnal year after
// it dates something other than a year book: a roll or record ("Rot. Parl. ",
// "temp. ", "anno "), a day ("14th February, ") or a year of grace ("1360, ").
var reNotYearBookBefore = regexp.MustCompile(
	`(?i:\b(?:anno|an|temp|a\.\s?d|rot|rolls?|pat|claus|parl|cart|esc|inq|fin|lib)\b[.,]?\s*(?:(?:of|de|in)\s+)?(?:the\s+)?)$` +
		`|(?i:\b(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\b[.,]?\s*)$` +
		`|\b1[0-9]{3}[.,;:)\]-]*\s*$`)

// reStatuteNear matches text in which a statute is named before the regnal
// year: in the same clause ("the statute de malefactoribus in parcis, ", "The
// Great Statute of Appeals, "), by the abbreviation directly before it ("by
// the st. ", "stat. "), or by the abbreviation at the head of a list the year
// continues ("upon the st. 13 R. 2. 5. and "). The year after it is the
// statute's. The "s" may be the long one, which the OCR reads as "f", or lost.
var reStatuteNear = regexp.MustCompile(
	`tatutes?\b[^;:.)]{0,36}$` +
		`|\b(?:[SsFf]tat?\.?|[SsFf]t\.|[Aa]cts?),?\s*(?:(?:of|de)\s+)?(?:the\s+)?$` +
		`|\b(?:[SsFf]tat\.|[SsFf]t\.)[^;:()]{0,30}\band\.?\s*$`)

// rePairedYear matches text that ends with the first of a pair of regnal
// years: "12 & ", "34 and ".
var rePairedYear = regexp.MustCompile(`\d\s*(?:&|and)\s*$`)

// reNotYearBookAfter matches what follows the number when the number is not a
// folio: the next regnal year of a list of them ("3 Hen. 7, 10 Hen. 7", "34
// and 35 Hen. 8"), a number before the next regnal year, as a footnote's is
// ("22 Edw. IV. 3 3 Henry VII., c. 1"), a section ("27 Hen. 8, 10, s. 1"), the
// volume of the citation after a regnal year that stood alone ("8 Ed. II. 4
// Inst. 140"), or a count of volumes ("to 46 Edw. III. 5 vols.").
var reNotYearBookAfter = regexp.MustCompile(
	`^(?:\s*(?:&|and)\s*\d{1,2})?\s*` + anyReign +
		`|^\s+\d{1,2}\s+` + anyReign +
		`|^[.,;]?\s*(?:ss?|sec|sect)\.\s*\d` +
		`|^[.,;]?\s*§` +
		`|^\s+[A-Z][a-z][\pL.&' ]{0,21}?[.,]?\s+\d{1,4}\b` +
		`|^\s+vols?\b`)

// reFolioEnds matches what follows a folio that a citation ends on or goes on
// from: a point, a bracket, the folio's side, or the end of the text.
var reFolioEnds = regexp.MustCompile(`^(?:\s?[ab]\b|[.,;:)\]]|\s\(|\s*$)`)

// reVersusInside matches a versus between two words.
var reVersusInside = regexp.MustCompile(`\s(?:v|vs|ads)\.?\s`)

// anyReign begins the name of any king or queen a regnal year is counted by.
const anyReign = `(?:Hen|lien|H\.|Edw|Ed\.|E\.|Ric|R\.|Eliz|El\.|Car|Cha|Jac|Jam|Geo|Wil|W\.|Wm|Ann|Vic|Ph|Mar|Joh)`

// NormalizeYearBooks rewrites every year-book citation in the text as "{regnal
// year} Y.B. {reign} {folio}". See the note at the top of this file.
//
// A regnal year, a reign and a number are a year-book citation when
//
//   - the year books of that reign cover the year,
//   - the number could be a folio of them: three digits at most, so that "21
//     Hen. VI. 1443" is a date, and not past what the reign's books run to,
//   - nothing before says it is a statute, a roll or a day, and
//   - the number is not itself the next regnal year.
//
// Some statutes cited without their "c." pass all of that and are read as year
// books. Of 25 citations spelled "Hen. VI." with no "c." that were read for
// issue #526, two were.
func NormalizeYearBooks(text string) string {
	matches := reYearBook.FindAllStringSubmatchIndex(text, -1)
	if matches == nil {
		return text
	}
	var b strings.Builder
	last := 0
	for _, m := range matches {
		start, cite, ok := yearBookAt(text, m)
		if !ok || start < last {
			continue
		}
		b.WriteString(text[last:start])
		b.WriteString(cite)
		last = m[1]
	}
	if last == 0 {
		return text
	}
	b.WriteString(text[last:])
	return b.String()
}

// yearBookAt decides whether a match of reYearBook is a year-book citation.
// If it is, it returns the citation as rewritten and where in the text the
// rewriting begins, which is the start of the match or of the label before it.
func yearBookAt(text string, m []int) (start int, cite string, ok bool) {
	start, end := m[0], m[1]
	// The regnal year is a number of its own (issue #365), and so is the
	// folio (issue #366), which may have its side after it, "13a".
	if start > 0 && (isASCIIAlnum(text[start-1]) || (text[start-1] == '.' && start > 1 && isASCIIDigit(text[start-2]))) {
		return 0, "", false
	}
	if end < len(text) && isASCIIAlnum(text[end]) && !isFolioSide(text, end) {
		return 0, "", false
	}
	king := text[m[4]:m[5]]
	reign, known := yearBookReigns[reignKey(king, text[m[6]:m[7]])]
	if !known {
		return 0, "", false
	}
	year, _ := strconv.Atoi(text[m[2]:m[3]])
	folio, _ := strconv.Atoi(text[m[8]:m[9]])
	if year < reign.from || year > reign.to || folio < 1 || folio > reign.maxFolio {
		return 0, "", false
	}
	// What follows may show the number to be something other than a folio.
	// A case name after it is not the abbreviation of a report whose volume
	// the number would be: "2 Hen. IV. 20 Taylor v. Needham, 2 Taunt. 281".
	if after := reNotYearBookAfter.FindString(text[end:]); after != "" && !reVersusInside.MatchString(after) {
		return 0, "", false
	}
	// What stands before: a label or a term, which is taken into the
	// citation, or words that make it something else.
	before := text[lookBehind(start):start]
	if loc := reYearBookLabel.FindStringSubmatchIndex(before); loc != nil {
		start -= len(before) - loc[2]
	} else {
		// A king's name in full is the way of a history, a calendar of
		// rolls or a table of charters more often than of a citation
		// ("Thirsk 23 Edward 1 24 Edward 1", "in 1 Edward II. 7 CRESSINGHAM"),
		// so without the label it must be pointed like one: "7 Henry VII.
		// 9;", "5 Henry VII, 10 a.".
		if len(strings.TrimRight(king, ".,")) > 4 {
			pointed := strings.ContainsAny(text[m[7]:m[8]], ".,;:")
			if !pointed || !reFolioEnds.MatchString(text[end:]) {
				return 0, "", false
			}
		}
		if reNotYearBookBefore.MatchString(before) || reStatuteNear.MatchString(before) {
			return 0, "", false
		}
		// A pair of regnal years, "12 & 13 Edw. IV", is a session of
		// parliament, except in the Rolls Series, whose volumes of Edward
		// I and Edward III are each two years.
		if rePairedYear.MatchString(before) && reign.maxFolio < 200 {
			return 0, "", false
		}
	}
	return start, strconv.Itoa(year) + " " + reign.standard + " " + strconv.Itoa(folio), true
}

// isFolioSide reports whether the letter at i is the side of a folio, "a" or
// "b" and no more: "13a.", "75b,".
func isFolioSide(text string, i int) bool {
	if text[i] != 'a' && text[i] != 'b' {
		return false
	}
	return i+1 == len(text) || !isASCIIAlnum(text[i+1])
}

// reignKey reduces a king's name and number as printed to the key of
// yearBookReigns: "Hen 6" for "Hen." and "VI", "H." and "6", "lien." and "Vl".
// It returns "" for a number that is not one to eight.
func reignKey(king, number string) string {
	var name string
	switch king[0] {
	case 'H', 'l', 'I':
		name = "Hen"
	case 'E':
		name = "Edw"
	case 'R':
		name = "Ric"
	}
	n := 0
	if len(number) == 1 && isASCIIDigit(number[0]) {
		n = int(number[0] - '0')
	} else {
		n = romanToEight(number)
	}
	if n == 0 {
		return ""
	}
	return name + " " + strconv.Itoa(n)
}

// romanToEight reads a roman numeral from one to eight as the OCR gives it,
// with an "l" or a "1" for an "I" and an "H" for two of them: "Ill" and "HI"
// are three, "VIll" eight, "1V" four.
func romanToEight(s string) int {
	s = strings.NewReplacer("l", "I", "1", "I", "H", "II").Replace(s)
	switch s {
	case "I":
		return 1
	case "II":
		return 2
	case "III":
		return 3
	case "IV", "IIII":
		return 4
	case "V":
		return 5
	case "VI":
		return 6
	case "VII":
		return 7
	case "VIII":
		return 8
	}
	return 0
}

// isYearBook reports whether a reporter spelling is one NormalizeYearBooks
// writes: the year books of a reign.
func isYearBook(abbr string) bool {
	return strings.HasPrefix(abbr, "Y.B. ")
}
