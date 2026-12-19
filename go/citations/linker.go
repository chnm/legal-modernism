package citations

import "github.com/google/uuid"

// WhitelistEntry holds the mapping from a found reporter abbreviation to its
// standardized form and metadata about the reporter type.
type WhitelistEntry struct {
	ReporterStandard *string
	ReporterCAP      *string
	UK               bool
	Junk             bool
	CAPDifferent     bool
	// SingleVol reports whether the reporter has only one volume, in which case
	// a citation to it means the same thing with or without a leading volume 1.
	// legalhist.reporters.single_vol is nullable, and an unclassified reporter
	// is loaded as false so the volume variant stays off it.
	SingleVol bool
	// Statute reports that the reporter row is type = 'statute': the spelling is
	// a regnal-year statute citation ("3 & 4 Will. 4, c. 74" read as volume 3,
	// reporter "Will.", page 4), which names no case in any source. The linker
	// skips it rather than probing (issue #246).
	Statute bool
	// CitedByYearFrom is the first year from which the reporter is cited by
	// year (legalhist.reporters.cited_by_year_from), or 0 when it never is.
	// From that year on its volume numbers restart every year, so "2 K.B. 1"
	// names a different case for every year of the series and the year is
	// part of the cite string the linker builds: "[1905] 2 K.B. 1" (issue
	// #312). A year before it is decoration on a volume-cited citation --
	// "(1889) 14 App. Cas. 337" -- and stays out of the string, which is what
	// lets one reporter row hold a volume-cited series and its year-cited
	// continuation (issue #314).
	CitedByYearFrom int
	// PagedVolumes is the number of volumes the reporter paginates as one run
	// (legalhist.reporters.paged_volumes), or 0. Dickens's Chancery Reports
	// are two volumes numbered straight through, which the English Reports
	// key by page alone ("Dick 500"), so "2 Dick. 500" is probed as "Dick 500"
	// too; a volume past the run is a real volume number and is not (issue
	// #331).
	PagedVolumes int
	// YearStart is the first year of the reporter
	// (legalhist.reporters.year_start), or 0 when the table gives none. A
	// document published before it cannot cite the reporter, which decides
	// between a spelling's two readings (issue #461).
	YearStart int
	// Jurisdiction is the reporter's legalhist.reporters.jurisdiction
	// ("us:sc", "uk:kb"), or "" when it has none. The linker compares it with
	// a citation's SourceJurisdiction to choose which of a spelling's two
	// readings to try first (issue #401).
	Jurisdiction string
	// Fallback is the reporter a spelling means when it does not mean its own
	// (legalhist.whitelist.fallback_standard), or nil. Some spellings name one
	// reporter in one jurisdiction or run of volumes and another elsewhere:
	// "Porter" is Porter's Indiana Reports, but in Alabama Porter's Alabama
	// Reports (issue #358). The linker tries the fallback only once the
	// spelling's own reading has failed in a way that says it was the wrong
	// reporter -- unless the citing document is of the fallback's
	// jurisdiction and not of the spelling's own, when the two trade places
	// (issue #401). Its fields describe the fallback reporter; it never has a
	// Fallback of its own.
	Fallback *WhitelistEntry
	// FallbackAnyMiss reports that the spelling's fallback is tried after any
	// miss of its own reading, a page miss included, rather than only after
	// one that says the reporter was wrong (legalhist.whitelist
	// .fallback_any_miss). Bare "N. J." in a treatise is the Law or the Equity
	// Reports, whose volume numbers run side by side, so an Equity cite finds
	// the Law Reports' volume and misses only at the page (issue #331).
	FallbackAnyMiss bool
	// StateReadings holds what the spelling means in the opinions of one
	// state, where that is another reporter than its own
	// (legalhist.whitelist_state_readings), keyed by the jurisdiction code of
	// the citing document, or nil. A court cites its own state's reports by
	// the shortest name that will do: "How." is Howard's United States
	// Reports everywhere but in New York, where it is Howard's Practice
	// Reports, and in Mississippi, where it is Howard's Mississippi Reports.
	// One fallback cannot hold both. The linker reads a citation from such a
	// state as the state's reporter first, and goes on to the spelling's
	// usual course when that finds no case (issue #522). Each entry
	// describes the state's reporter and has no readings of its own.
	StateReadings map[string]*WhitelistEntry
}

// DiffVolEntry maps an original volume number to the corresponding CAP volume
// and reporter abbreviation for reporters with different numbering schemes.
type DiffVolEntry struct {
	CAPVol      int
	CAPReporter string
}

// ERCase is what one English Reports cite string resolves to. A cite that
// several cases share resolves to no case at all: nominate-reporter pages often
// carry many short decisions, so 40,677 of the 185,538 distinct cite strings
// (21.9%) belong to more than one case, and resolving those to an arbitrary one
// was issue #256.
//
// Ambiguous cites stay in the map rather than being dropped, which is the one
// way this differs from the policy LoadCAPCitations enforces with its HAVING
// clause. A cite the corpus knows but cannot resolve and a cite it has never
// seen are different failures, and the linker reports them as different tiers
// (uk_page_ambiguous against uk_page_absent), so the key has to survive the load
// for the distinction to be available at link time.
type ERCase struct {
	ID        string // the case; empty when Ambiguous
	Ambiguous bool   // the cite string belongs to more than one case
	Cases     int    // how many cases share the cite string; 1 when unambiguous
	// IDs are the cases that share an ambiguous cite string, in order of id,
	// and nil when the cite is unambiguous. The printed case name can pick
	// one of them (issue #323); without a name the cite still links to none.
	IDs []string
}

// ERNames are the two names the English Reports data record for a case:
// er_name, the title as the reprint prints it ("Wetherell against Clerkson"),
// and murrell_title, the short title of Murrell's index ("Wetherell v
// Clerkson"). Either may be empty, and a few records carry the wrong case in
// one of them (issue #460), so a printed name is compared with both.
type ERNames struct {
	Name  string
	Title string
}

// SharedCase is one of the CAP cases that share a first-page cite string, with
// how many pages it occupies (issue #359). The cases that begin on one page are
// nearly always a decision of some length and one or more memorandum decisions
// of a page or less, printed in the space the longer one leaves, so the pages
// are what tell them apart. Pages is CAP's last_page - first_page + 1, or 0 when
// CAP records no page range or an inverted one. It is a length, not an end
// page, because the scanned pagination can be offset from the cited one: CAP's
// first_page and last_page are the pagination of the scanned printing, which
// for ~2,770 volumes is offset from the pagination the citation uses.
type SharedCase struct {
	ID    int64
	Pages int
}

// UnlinkedCitation is a raw citation fetched from the database for linking.
// It carries nothing that says which corpus it came from: the cascade links a
// citation from a treatise page and one from a CAP opinion the same way.
type UnlinkedCitation struct {
	ID           uuid.UUID
	Raw          string
	Volume       *int
	ReporterAbbr string
	Page         int
	// Year is the year the citation was cited by, recorded by the year detector
	// for reporters flagged cited_by_year, and nil otherwise.
	Year *int
	// SourceYear is the year of the document the citation appears in:
	// moml.volumes.year for a treatise page, cap.cases.decision_year for a CAP
	// opinion, and nil when it is unknown. The linker refuses a link to a case
	// decided in a later year (issue #319); a nil year refuses nothing. The
	// corpus store fills it when it streams the citation, which is how the
	// one corpus-specific fact the cascade needs reaches it without the
	// cascade knowing the corpus.
	SourceYear *int
	// SourceJurisdiction is the jurisdiction of the document the citation
	// appears in, in legalhist.reporters.jurisdiction's codes: the citing
	// case's state for a CAP opinion ("us:ny"), through
	// legalhist.cap_jurisdiction_codes; "uk" for a page of a British treatise
	// (moml.treatises.jurisdiction, issue #461); and "" for a case with no
	// code, an American treatise, or a volume that is not a treatise. A spelling
	// whose fallback reporter is of this jurisdiction, and whose own reporter
	// is not, is read as the fallback first (issue #401).
	SourceJurisdiction string
	// CaseName is the case name the detector read before the citation
	// (citations_unlinked.case_name, issue #387), or "" when it found none.
	// The linker compares it with the name of a case it is about to link, and
	// looks for the case of that name in the cited volume when the cited page
	// begins no case or begins another (issue #323).
	CaseName string
	// CaseNameSource is how the detector found the name
	// (citations_unlinked.case_name_source): CaseNameDirect, CaseNameParallel
	// or CaseNameTable, and "" when there is none. A name inherited from the
	// citation before (CaseNameParallel) is a guess that the two cite one
	// case; when they do not, it is another case's name, so it can support a
	// link but is not held against one.
	CaseNameSource string
}

// StubCase is the identity of a stub case, a row of legalhist.stub_cases: a
// case no source holds, known only by its citation. Cite is the key, built
// from the other fields as "[{vol_year}] {volume} {reporter_standard} {page}";
// VolYear is the citation year that keys a reporter cited by year, and Volume
// is nil only when there is one.
type StubCase struct {
	Cite             string
	ReporterStandard string
	VolYear          *int
	Volume           *int
	Page             int
}

// LinkResult records the outcome of attempting to link a single citation.
type LinkResult struct {
	CitationID     uuid.UUID
	Status         string
	MatchTier      string // how far the cascade got, see the Tier constants; "" (SQL NULL) for skipped
	CAPCaseID      *int64
	CodeReporterID *int64
	ERCaseID       *string
	StubCite       *string // legalhist.stub_cases key, set only for StatusLinkedStub
	// Stub is the stub case the cascade made for this citation, when the link
	// is to one it made (issue #533): the row of legalhist.stub_cases that
	// StubCite names, which the ledger registers before it saves the link
	// and records on the link as its stub_candidate. Nil for every other
	// result, a link to a stub someone identified included, since that row
	// is already in the registry and the link does not depend on a count.
	Stub           *StubCase
	CiteCleaned    *string // reporter abbreviation standardized via whitelist; nil for skipped
	CiteNormalized *string // after diffvols transformation (equals CiteCleaned if no transformation); nil for skipped
	CiteLinked     *string // the cite string that matched, nil if no match
	// ReporterStandard is the reporter the citation was read as
	// (legalhist.reporters.reporter_standard): the one whose cascade produced
	// this result, a link or a miss. It is not always the reporter the
	// whitelist lists the spelling for. A spelling can be read as its
	// fallback, as what it means in the citing state, or as a reporter found
	// by the printed case name, and a spelling the whitelist does not list
	// can be read loosely as one it does. Everything that counts citations by
	// reporter reads this and not the whitelist row of the spelling (issues
	// #530 and #531). Set for a statute too, whose reporter is its Stat. row;
	// nil for a citation nothing read (skipped_junk, skipped_not_whitelisted).
	ReporterStandard *string
	// NameCheck is how the printed case name compared with the linked case's
	// recorded name: "full", "single", "partial" or "mismatch", and "" (SQL
	// NULL) when the citation has no printed name, the case no recorded one,
	// or the link is to a stub or the code reporter, which have no names
	// (issue #323).
	NameCheck string
}

// Status constants for link results.
const (
	StatusLinkedCAP            = "linked_cap"
	StatusLinkedCodeReporter   = "linked_code_reporter"
	StatusLinkedEnglishReports = "linked_english_reports"
	// StatusLinkedStub: the citation names a case no source holds, and the
	// link is to its row of legalhist.stub_cases, the registry of such cases
	// (issue #248). The linker makes the row itself, for every citation with
	// a volume and a page whose reporter is in no source (issue #533), and
	// the link it writes is provisional: make db-stubs afterwards sends the
	// links to a stub cited fewer than five times in the two corpora back to
	// no_match, so that in a finished ledger a stub link is to a string that
	// recurs. The link carries less than a link to a real case -- the
	// record knows only the cite string -- which is why it has its own status
	// rather than borrowing one of the source-backed ones. It still matches
	// the linked% pattern every dashboard consumer keys on, by design: a stub
	// link is a citation found, and match_tier is what splits it out.
	StatusLinkedStub            = "linked_stub"
	StatusSkippedNotWhitelisted = "skipped_not_whitelisted"
	StatusSkippedJunk           = "skipped_junk"
	StatusSkippedStatute        = "skipped_statute"
	StatusNoMatch               = "no_match"
)

// Tier constants for LinkResult.MatchTier: how far the linking cascade got with
// a citation. Status says whether a citation linked; the tier says why it did
// not, or which probe succeeded when it did. Without it the 20M no_match rows
// are undifferentiated and the reason has to be re-derived by query.
//
// The failure tiers carry a route prefix (us_/uk_) rather than a target prefix
// because a failure exhausts the whole cascade: a US no_match missed CAP and the
// FreeLaw crosswalk and the code reporter, so naming any one target would be a
// half-truth. They report the closest approach across every target probed,
// ordered reporter_absent (nothing to match against) through page_absent (right
// reporter, right volume, wrong page: a pin cite into a case, or a case the
// source lacks; the cascade no longer tells them apart, issue #393). volume_missing sits
// beside volume_absent rather than below it: both mean the volume step failed,
// but for a different reason — the citation carried no volume for the probes to
// look up, so nothing is known about coverage (issue #261). anachronistic stands
// apart from that ladder: the cascade did find a case, and refused it because
// the case was decided after the citing document, a treatise volume or an
// opinion's case (issue #319). The
// success tiers name the target that produced the link, since exactly one did.
//
// The values are constrained in SQL by chk_citation_links_match_tier; adding one
// here needs a migration to widen that constraint.
const (
	// no_match, US route (CAP -> FreeLaw -> alternate spellings -> code reporter).
	TierUSReporterAbsent  = "us_reporter_absent"  // no probed reporter spelling appears in any US source
	TierUSDiffVolsMissing = "us_diffvols_missing" // reporter renumbers in CAP, but no reporters_diffvols row covers this volume
	TierUSVolumeAbsent    = "us_volume_absent"    // reporter present, this volume never appears
	TierUSVolumeMissing   = "us_volume_missing"   // reporter present, but the citation carries no volume to look up
	TierUSPageAbsent      = "us_page_absent"      // reporter and volume present, page is not a first-page cite
	TierUSPageAmbiguous   = "us_page_ambiguous"   // the cite is one several CAP cases share, none of them longest (#359)
	TierUSAnachronistic   = "us_anachronistic"    // every case found was decided after the citing document
	TierUSNameMismatch    = "us_name_mismatch"    // the case at the cite has another name than the one printed, and no case of that name is in the volume (#323; refused and not kept, as decided on #498)

	// no_match, UK route (English Reports).
	TierUKReporterAbsent = "uk_reporter_absent"
	TierUKVolumeAbsent   = "uk_volume_absent"
	TierUKVolumeMissing  = "uk_volume_missing"
	TierUKPageAbsent     = "uk_page_absent"
	// TierUKPageAmbiguous: the cite string belongs to more than one English
	// Reports case, so there is nothing to link to (#256).
	TierUKPageAmbiguous = "uk_page_ambiguous"
	// TierUKAnachronistic: every case found was decided after the citing
	// document, judged by murrell_year, or er_year where Murrell gives none.
	TierUKAnachronistic = "uk_anachronistic"
	// TierUKNameMismatch: as TierUSNameMismatch, in the English Reports.
	TierUKNameMismatch = "uk_name_mismatch"

	// linked_*: which probe produced the link.
	TierCAPDirect             = "cap_direct"               // cap.citations, under the normalized cite
	TierCAPSharedLongest      = "cap_shared_longest"       // a cite several CAP cases share, linked to the longest of them (#359)
	TierCAPFreelaw            = "cap_freelaw"              // freelaw.cite_to_cap, under the normalized cite
	TierCAPAltSpelling        = "cap_alt_spelling"         // cap.citations, under a reporters_abbreviations alternate
	TierCAPFreelawAltSpelling = "cap_freelaw_alt_spelling" // freelaw.cite_to_cap, under an alternate
	TierCodeDirect            = "code_direct"              // legalhist.code_reporter, under the cleaned cite
	TierERDirect              = "er_direct"                // english_reports.cases
	TierStubDirect            = "stub_direct"              // legalhist.stub_cases: a stub made from the citation, or one someone identified (#248, #533)

	// linked_*, by the printed case name (#323). The cite alone did not
	// settle the case: several cases share it, or the page it names begins no
	// case or a case of another name, and a case of the printed name is in
	// the cited volume.
	TierCAPSharedName = "cap_shared_name" // a cite several CAP cases share, linked to the one of the printed name
	TierCAPNamePin    = "cap_name_pin"    // the case of the printed name that begins before the cited page of the volume: a pin cite
	TierCAPNamePage   = "cap_name_page"   // the case of the printed name that begins after the cited page: a misprinted or misread page
	// TierCAPPinMarked is a pin cite linked without a name: the citation says
	// in words that its page is inside the case ("223 Mo. l. c. 501", "144
	// N. Y., at page 688"), and one case of the cited volume holds the page
	// (issue #522).
	TierCAPPinMarked  = "cap_pin_marked"
	TierCAPNameVolume = "cap_name_volume" // the case of the printed name that begins on the cited page of another volume of the reporter: a volume misprinted, misread or left out (#249)
	TierERSharedName  = "er_shared_name"  // as cap_shared_name, in the English Reports
	TierERNamePin     = "er_name_pin"     // as cap_name_pin
	TierERNamePage    = "er_name_page"    // as cap_name_page
	TierERNameVolume  = "er_name_volume"  // as cap_name_volume

	// A spelling nothing reads, linked because under exactly one reporter it
	// is near a case begins on the cited page under the printed name (#506).
	TierCAPNameSpelling = "cap_name_spelling"
	TierERNameSpelling  = "er_name_spelling"
)
