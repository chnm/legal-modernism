package linker

import (
	"context"
	"fmt"
	"log/slog"

	"github.com/lmullen/legal-modernism/go/citations"
	"github.com/lmullen/legal-modernism/go/sources"
)

// Load reads every lookup table the cascade needs from store and assembles the
// Tables. It logs each step at INFO, as the drivers always have, because the loads take the first
// minutes of a run and a log that goes quiet there cannot be told from a hang.
// The error names the step that failed.
//
// The lookups are the same for every corpus: what differs between cite-linker
// and cite-linker-cap is only where the citations come from and where the
// results go, which is Run's Ledger.
func Load(ctx context.Context, store citations.LinkerStore) (*Tables, error) {
	slog.Info("loading reporter whitelist")
	whitelist, err := store.GetReporterWhitelist(ctx)
	if err != nil {
		return nil, fmt.Errorf("could not load reporter whitelist: %w", err)
	}
	slog.Info("loaded reporter whitelist", "entries", len(whitelist))

	slog.Info("loading diff-vols mapping")
	diffvols, err := store.GetDiffVols(ctx)
	if err != nil {
		return nil, fmt.Errorf("could not load diff-vols mapping: %w", err)
	}
	slog.Info("loaded diff-vols mapping", "reporters", len(diffvols))

	slog.Info("loading CAP citations")
	capCites, err := store.LoadCAPCitations(ctx)
	if err != nil {
		return nil, fmt.Errorf("could not load CAP citations: %w", err)
	}
	slog.Info("loaded CAP citations", "entries", len(capCites))

	slog.Info("loading shared CAP citations")
	capShared, err := store.LoadCAPSharedCitations(ctx)
	if err != nil {
		return nil, fmt.Errorf("could not load shared CAP citations: %w", err)
	}
	slog.Info("loaded shared CAP citations", "entries", len(capShared))

	slog.Info("loading FreeLaw cite crosswalk")
	freelawCites, err := store.LoadFreelawCites(ctx)
	if err != nil {
		return nil, fmt.Errorf("could not load FreeLaw cite crosswalk: %w", err)
	}
	if len(freelawCites) == 0 {
		slog.Warn("FreeLaw cite crosswalk is empty; the FreeLaw fallback will do nothing — refresh the freelaw.cite_to_cap materialized view")
	}
	slog.Info("loaded FreeLaw cite crosswalk", "entries", len(freelawCites))

	slog.Info("loading reporter alternate abbreviations")
	altAbbrs, err := store.LoadReporterAltAbbrs(ctx)
	if err != nil {
		return nil, fmt.Errorf("could not load reporter alternate abbreviations: %w", err)
	}
	altCount := 0
	for _, alts := range altAbbrs {
		altCount += len(alts)
	}
	// The alternate total is the number that shows #289's rule took effect: the
	// loader leaves out every alternate that is another reporter's standard.
	slog.Info("loaded reporter alternate abbreviations", "reporters", len(altAbbrs), "alternates", altCount)

	slog.Info("loading code reporter citations")
	codeCites, err := store.LoadCodeReporterCitations(ctx)
	if err != nil {
		return nil, fmt.Errorf("could not load code reporter citations: %w", err)
	}
	slog.Info("loaded code reporter citations", "entries", len(codeCites))

	slog.Info("loading English Reports citations")
	erCites, err := store.LoadEnglishReportsCitations(ctx)
	if err != nil {
		return nil, fmt.Errorf("could not load English Reports citations: %w", err)
	}
	erUnambiguous := 0
	for _, er := range erCites {
		if !er.Ambiguous {
			erUnambiguous++
		}
	}
	// The ambiguous count is the one number that shows #256's policy took effect,
	// so it is logged once at startup rather than left to be re-derived by query.
	slog.Info("loaded English Reports citations",
		"entries", len(erCites),
		"unambiguous", erUnambiguous,
		"ambiguous", len(erCites)-erUnambiguous)

	// The stub registry is built from both linkers' misses (make db-stubs,
	// issue #346), so on the first run after a re-detection it is empty or
	// stale; that is expected, and the truncate-and-relink that follows
	// db-stubs is what links the citations to it. Warn rather than fail so the
	// pipeline order is visible in the log without blocking a run that does
	// not need it.
	slog.Info("loading stub cases")
	stubs, err := store.LoadStubCases(ctx)
	if err != nil {
		return nil, fmt.Errorf("could not load stub cases: %w", err)
	}
	if len(stubs) == 0 {
		slog.Warn("no stub cases loaded; citations to reporters no source covers stay no_match — the registry is built by make db-stubs from the linkers' misses, then a truncate and relink links citations to it")
	}
	slog.Info("loaded stub cases", "entries", len(stubs))
	namedStubs, err := store.LoadNamedStubCases(ctx)
	if err != nil {
		return nil, fmt.Errorf("could not load named stub cases: %w", err)
	}
	slog.Info("loaded named stub cases", "entries", len(namedStubs))

	// The years that refuse an anachronistic link (issue #319): those of the
	// cases; the citing document's year arrives on each citation. The CAP map
	// is the large one, a year for each of the 6.9M cases.
	slog.Info("loading case years")
	years, err := LoadYears(ctx, store)
	if err != nil {
		return nil, fmt.Errorf("could not load case years: %w", err)
	}
	slog.Info("loaded case years",
		"cap_cases", len(years.CAP), "code_cases", len(years.Code), "er_cases", len(years.ER))

	// The recorded names of the cases, compared with the case name printed
	// before a citation (issue #323).
	slog.Info("loading case names")
	var names Names
	if names.CAP, err = store.LoadCAPCaseNames(ctx); err != nil {
		return nil, fmt.Errorf("could not load CAP case names: %w", err)
	}
	if names.ER, err = store.LoadERCaseNames(ctx); err != nil {
		return nil, fmt.Errorf("could not load English Reports case names: %w", err)
	}
	// How long each CAP case is, for finding the case a pin cite falls in
	// (issue #522).
	if names.CAPPages, err = store.LoadCAPCasePages(ctx); err != nil {
		return nil, fmt.Errorf("could not load CAP case pages: %w", err)
	}
	// The recorded names go through the detectors' OCR corrections before
	// they are compared, as the printed ones did (see Names.Rewrite).
	ocr, err := store.LoadOCRCorrections(ctx)
	if err != nil {
		return nil, fmt.Errorf("could not load OCR corrections: %w", err)
	}
	names.Rewrite = sources.NewOCRReplacer(ocr).Replace
	if len(names.CAP) == 0 && len(names.ER) == 0 {
		slog.Warn("no case names loaded; no link will be checked against the printed case name (issue #323)")
	}
	slog.Info("loaded case names", "cap_cases", len(names.CAP), "er_cases", len(names.ER), "cap_cases_paged", len(names.CAPPages), "ocr_corrections", len(ocr))

	// Assemble the lookup tables, which also walks every loaded cite string once
	// to build the reporter/volume indexes a no_match is attributed with.
	slog.Info("indexing cite strings by reporter and volume")
	t := NewTables(whitelist, diffvols, capCites, capShared, freelawCites, altAbbrs, codeCites, erCites, stubs, years)
	t.namedStubs = stubIndex(namedStubs)
	t.SetNames(names)

	// The reporters' titles, for reading a spelling nothing lists by the case
	// name printed with it (issue #506).
	slog.Info("loading reporter titles")
	titles, err := store.LoadReporterTitles(ctx)
	if err != nil {
		return nil, fmt.Errorf("could not load reporter titles: %w", err)
	}
	t.SetReporterTitles(titles)
	slog.Info("indexed near spellings", "reporters", len(t.near.entries), "spellings", len(t.near.keys), "remnants", len(t.near.byDeletion))
	stats := t.Stats()
	slog.Info("indexed cite strings",
		"us_reporters", stats.USReporters, "us_volumes", stats.USVolumes,
		"uk_reporters", stats.UKReporters, "uk_volumes", stats.UKVolumes)
	return t, nil
}
