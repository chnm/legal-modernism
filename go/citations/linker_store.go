package citations

import (
	"context"

	"github.com/lmullen/legal-modernism/go/sources"
)

// LinkerStore is the lookup tables every linker loads before it links anything:
// the whitelist, the cite strings of every source, the stub registry and the
// years. None of them belongs to a corpus, which is why
// cite-linker and cite-linker-cap share one implementation. The corpus's own
// tables, where the citations come from and the results go, are a CorpusStore.
type LinkerStore interface {
	// GetReporterWhitelist loads the full reporter whitelist into memory.
	GetReporterWhitelist(ctx context.Context) (map[string]*WhitelistEntry, error)

	// GetDiffVols loads the volume mapping for reporters with different numbering.
	// The outer key is reporter_standard, inner key is original volume number.
	GetDiffVols(ctx context.Context) (map[string]map[int]*DiffVolEntry, error)

	// LoadCAPCitations loads CAP citations into memory as cite -> case ID.
	// Cites that belong to more than one case are dropped, mirroring
	// freelaw.cite_to_cap, so an ambiguous cite is a miss rather than a link
	// to an arbitrary case.
	LoadCAPCitations(ctx context.Context) (map[string]int64, error)

	// LoadCAPSharedCitations loads the cites LoadCAPCitations drops, those
	// belonging to more than one CAP case, as cite -> those cases with their
	// page counts, longest first. The linker links such a cite to the longest
	// of the cases, and reports an ambiguity rather than an absence when the
	// longest is not unique (issue #359).
	LoadCAPSharedCitations(ctx context.Context) (map[string][]SharedCase, error)

	// LoadFreelawCites loads the FreeLaw parallel-citation crosswalk
	// (freelaw.cite_to_cap) into memory as cite -> cap_case_id. The linker uses
	// it as a fallback after the exact cap.citations lookup misses.
	LoadFreelawCites(ctx context.Context) (map[string]int64, error)

	// LoadReporterAltAbbrs loads legalhist.reporters_abbreviations into memory as
	// reporter_standard -> list of alternate abbreviations, in a deterministic
	// order. The linker probes the CAP and FreeLaw maps with each alternate
	// spelling after the canonical reporter_standard / reporter_cap forms miss,
	// recovering matches where our reporter string and the other source's
	// disagree. An alternate that is itself a reporter_standard in
	// legalhist.reporters is not loaded: a standard spelling trumps an
	// alternative one (issue #289).
	LoadReporterAltAbbrs(ctx context.Context) (map[string][]string, error)

	// LoadCodeReporterCitations loads code reporter citations into memory as
	// cite -> id, keyed by both the official citation and the individual
	// parallel citations. Cites that belong to more than one row are dropped,
	// as in LoadCAPCitations.
	LoadCodeReporterCitations(ctx context.Context) (map[string]int64, error)

	// LoadEnglishReportsCitations loads all English Reports citations into memory
	// as cite string -> ERCase, keyed by both the E.R. reprint cite and the
	// nominate parallel cite. Unlike LoadCAPCitations, a cite belonging to more
	// than one case is kept as a key and marked ambiguous rather than dropped, so
	// the linker can distinguish a cite it cannot resolve from one it never saw.
	LoadEnglishReportsCitations(ctx context.Context) (map[string]ERCase, error)

	// LoadStubCases loads the keys of legalhist.stub_cases as a set: the cite
	// strings of cases no source holds but that the corpus cites often enough
	// to treat as real (issue #248). The keys take the "{volume}
	// {reporter_standard} {page}" form of cite_cleaned, which is what the linker
	// probes with. An empty set is not an error; it is the state before the
	// registry has been built (make db-stubs).
	LoadStubCases(ctx context.Context) (map[string]struct{}, error)

	// LoadNamedStubCases loads the keys of the stubs that have a row in
	// legalhist.stub_case_metadata: the cases someone identified, as against
	// the cite strings make db-stubs counted up. The linker takes one of these
	// for a case missing from a reporter a source does hold (issue #459).
	LoadNamedStubCases(ctx context.Context) (map[string]struct{}, error)

	// LoadCAPCaseYears loads cap.cases.decision_year keyed by case id. The
	// linker refuses a link to a case decided after the citing document's year
	// (issue #319), which the corpus store puts on each citation as SourceYear.
	LoadCAPCaseYears(ctx context.Context) (map[int64]int, error)

	// LoadCodeReporterYears loads legalhist.code_reporter.decision_year keyed
	// by id, for the same test.
	LoadCodeReporterYears(ctx context.Context) (map[int64]int, error)

	// LoadERCaseYears loads the year of each English Reports case keyed by id,
	// for the same test: murrell_year, falling back to er_year where Murrell
	// gives none.
	LoadERCaseYears(ctx context.Context) (map[string]int, error)

	// LoadCAPCaseNames loads cap.cases.name_abbreviation keyed by case id, for
	// comparing with the case name printed before a citation (issue #323).
	LoadCAPCaseNames(ctx context.Context) (map[int64]string, error)

	// LoadCAPCasePages loads, for each CAP case of more than one page, the
	// number of pages after its first (last_page - first_page), keyed by case
	// id. The linker uses it to find the case a pin cite falls in (issue
	// #522). A case of one page, or with no page numbers, is left out.
	LoadCAPCasePages(ctx context.Context) (map[int64]int32, error)

	// LoadERCaseNames loads the two names of each English Reports case keyed
	// by id, for the same comparison.
	LoadERCaseNames(ctx context.Context) (map[string]ERNames, error)

	// LoadOCRCorrections loads legalhist.ocr_corrections, the substitutions
	// the detectors apply to a document before detecting. The linker applies
	// them to a recorded case name before comparing it with a printed one,
	// which was read from the corrected text (issue #323).
	LoadOCRCorrections(ctx context.Context) ([]*sources.OCRSubstitution, error)

	// LoadReporterTitles loads legalhist.reporters.reporter_title keyed by
	// reporter_standard, statute rows left out. The linker finds by them the
	// reporter a spelling writes out or abbreviates in a way the whitelist
	// does not list (issue #506).
	LoadReporterTitles(ctx context.Context) (map[string]string, error)
}
