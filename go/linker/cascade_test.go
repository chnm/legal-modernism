package linker

import (
	"testing"

	"github.com/google/uuid"
	"github.com/lmullen/legal-modernism/go/citations"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func ptr[T any](v T) *T { return &v }

func TestLinkCitation(t *testing.T) {
	usStd := "U.S."
	qbStd := "Q.B."
	statStd := "Stat."
	tothStd := "Toth"
	massStd := "Mass."
	croStd := "Cro Eliz"
	vernStd := "Vern"
	alaStd := "Ala."
	aleynStd := "Al"
	kebStd := "Keb"
	amDecStd := "Am. Dec."
	sergStd := "Serg. & Rawl."
	abrStd := "A.B.R."
	ltStd := "L.T."
	kbStd := "K.B."
	southStd := "South."
	njlCAP := "N.J.L."
	hunStd := "Hun"
	nyscCAP := "N.Y. Sup. Ct."
	nyStd := "N.Y."
	gaStd := "Ga."
	kanStd := "Kan."
	howardStd := "Howard"
	howStd := "How."
	denStd := "Den"
	denioStd := "Denio"
	stewartStd := "Stewart"
	stewStd := "Stew."
	njEqCAP := "N.J. Eq."
	// Issue #358: spellings with a second reading.
	howard := &citations.WhitelistEntry{ReporterStandard: &howardStd, Fallback: &citations.WhitelistEntry{ReporterStandard: &howStd}}
	den := &citations.WhitelistEntry{ReporterStandard: &denStd, UK: true, Fallback: &citations.WhitelistEntry{ReporterStandard: &denioStd}}
	stewart := &citations.WhitelistEntry{ReporterStandard: &stewartStd, ReporterCAP: &njEqCAP, Fallback: &citations.WhitelistEntry{ReporterStandard: &stewStd}}
	// Issue #401: bare "Hill" is Hill's three volumes of S.C. Law Reports
	// (19-21 S.C.L.) and falls back to Hill's New York Reports, which CAP
	// spells "Hill & Den.".
	hillStd := "Hill"
	sclCAP := "S.C.L."
	hillNYStd := "Hill (N.Y.)"
	hillDenCAP := "Hill & Den."
	hill := &citations.WhitelistEntry{ReporterStandard: &hillStd, ReporterCAP: &sclCAP, CAPDifferent: true, Jurisdiction: "us:sc",
		Fallback: &citations.WhitelistEntry{ReporterStandard: &hillNYStd, ReporterCAP: &hillDenCAP, Jurisdiction: "us:ny"}}
	hillDiffvols := map[string]map[int]*citations.DiffVolEntry{"Hill": {
		1: {CAPVol: 19, CAPReporter: "S.C.L."}, 2: {CAPVol: 20, CAPReporter: "S.C.L."}, 3: {CAPVol: 21, CAPReporter: "S.C.L."},
	}}
	// Issue #331: "N. J." is the Law Reports, then the Equity Reports, after
	// any miss; "Dick." is Dickens's two volumes, paged straight through, then
	// Dickinson's New Jersey Equity Reports.
	njlStd := "N.J.L."
	njEqStd := "N.J. Eq."
	nj := &citations.WhitelistEntry{ReporterStandard: &njlStd, Jurisdiction: "us:nj", FallbackAnyMiss: true,
		Fallback: &citations.WhitelistEntry{ReporterStandard: &njEqStd, Jurisdiction: "us:nj"}}
	dickStd := "Dick"
	dickEqStd := "Dick. Eq."
	dick := &citations.WhitelistEntry{ReporterStandard: &dickStd, UK: true, SingleVol: true, PagedVolumes: 2, Jurisdiction: "uk:ch",
		Fallback: &citations.WhitelistEntry{ReporterStandard: &dickEqStd, ReporterCAP: &njEqCAP, CAPDifferent: true, Jurisdiction: "us:nj"}}
	dickDiffvols := map[string]map[int]*citations.DiffVolEntry{"Dick. Eq.": {
		2: {CAPVol: 47, CAPReporter: "N.J. Eq."}, 3: {CAPVol: 48, CAPReporter: "N.J. Eq."},
	}}

	tests := []struct {
		name         string
		cite         citations.UnlinkedCitation
		whitelist    map[string]*citations.WhitelistEntry
		diffvols     map[string]map[int]*citations.DiffVolEntry
		capCites     map[string]int64
		capShared    map[string][]citations.SharedCase
		freelawCites map[string]int64
		altAbbrs     map[string][]string
		codeCites    map[string]int64
		erCites      map[string]citations.ERCase
		namedStubs   map[string]struct{}
		years        Years
		wantStatus   string
		wantTier     string
		wantCAPID    *int64
		wantCodeID   *int64
		wantERID     *string
		wantLinked   *string
		wantStub     *string
		// wantMade is the stub the cascade is to make from the citation
		// itself, for the ledger to register; nil when it makes none.
		wantMade *citations.StubCase
	}{
		{
			name:         "exact CAP hit wins over FreeLaw",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:    map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:     map[string]int64{"5 U.S. 10": 111},
			freelawCites: map[string]int64{"5 U.S. 10": 222},
			wantStatus:   citations.StatusLinkedCAP,
			wantTier:     citations.TierCAPDirect,
			wantCAPID:    ptr(int64(111)),
			wantLinked:   ptr("5 U.S. 10"),
		},
		{
			name:         "CAP miss, FreeLaw hit links to CAP case",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:    map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:     map[string]int64{},
			freelawCites: map[string]int64{"5 U.S. 10": 222},
			wantStatus:   citations.StatusLinkedCAP,
			wantTier:     citations.TierCAPFreelaw,
			wantCAPID:    ptr(int64(222)),
			wantLinked:   ptr("5 U.S. 10"),
		},
		{
			name:         "CAP miss, FreeLaw miss falls through to code reporter",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(2), ReporterAbbr: "Stat.", Page: 30},
			whitelist:    map[string]*citations.WhitelistEntry{"Stat.": {ReporterStandard: &statStd}},
			capCites:     map[string]int64{},
			freelawCites: map[string]int64{},
			codeCites:    map[string]int64{"2 Stat. 30": 999},
			wantStatus:   citations.StatusLinkedCodeReporter,
			wantTier:     citations.TierCodeDirect,
			wantCodeID:   ptr(int64(999)),
			wantLinked:   ptr("2 Stat. 30"),
		},
		{
			name:         "CAP miss, FreeLaw miss, code miss is no_match",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:    map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:     map[string]int64{"5 U.S. 11": 1},
			freelawCites: map[string]int64{},
			codeCites:    map[string]int64{},
			wantStatus:   citations.StatusNoMatch,
			wantTier:     citations.TierUSPageAbsent,
			wantLinked:   nil,
		},
		{
			name:         "FreeLaw is not consulted for UK reporters",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(1), ReporterAbbr: "Q.B.", Page: 20},
			whitelist:    map[string]*citations.WhitelistEntry{"Q.B.": {ReporterStandard: &qbStd, UK: true}},
			freelawCites: map[string]int64{"1 Q.B. 20": 222},
			erCites:      map[string]citations.ERCase{"1 Q.B. 20": {ID: "er-1", Cases: 1}},
			wantStatus:   citations.StatusLinkedEnglishReports,
			wantTier:     citations.TierERDirect,
			wantERID:     ptr("er-1"),
			wantLinked:   ptr("1 Q.B. 20"),
		},
		{
			name:         "alt_abbr FreeLaw hit recovers a no_match",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:    map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:     map[string]int64{},
			freelawCites: map[string]int64{"5 US 10": 333}, // CourtListener spelling, no periods
			altAbbrs:     map[string][]string{"U.S.": {"US"}},
			wantStatus:   citations.StatusLinkedCAP,
			wantTier:     citations.TierCAPFreelawAltSpelling,
			wantCAPID:    ptr(int64(333)),
			wantLinked:   ptr("5 US 10"),
		},
		{
			name:         "direct CAP hit wins over alt_abbr",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:    map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:     map[string]int64{"5 U.S. 10": 111},
			freelawCites: map[string]int64{"5 US 10": 333},
			altAbbrs:     map[string][]string{"U.S.": {"US"}},
			wantStatus:   citations.StatusLinkedCAP,
			wantTier:     citations.TierCAPDirect,
			wantCAPID:    ptr(int64(111)),
			wantLinked:   ptr("5 U.S. 10"),
		},
		{
			name:         "direct FreeLaw-normalized hit wins over alt_abbr",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:    map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:     map[string]int64{},
			freelawCites: map[string]int64{"5 U.S. 10": 222, "5 US 10": 333},
			altAbbrs:     map[string][]string{"U.S.": {"US"}},
			wantStatus:   citations.StatusLinkedCAP,
			wantTier:     citations.TierCAPFreelaw,
			wantCAPID:    ptr(int64(222)),
			wantLinked:   ptr("5 U.S. 10"),
		},
		{
			name:         "alt_abbr miss falls through to code reporter",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(2), ReporterAbbr: "Stat.", Page: 30},
			whitelist:    map[string]*citations.WhitelistEntry{"Stat.": {ReporterStandard: &statStd}},
			capCites:     map[string]int64{},
			freelawCites: map[string]int64{},
			altAbbrs:     map[string][]string{"Stat.": {"Statx"}}, // present but never matches FreeLaw
			codeCites:    map[string]int64{"2 Stat. 30": 999},
			wantStatus:   citations.StatusLinkedCodeReporter,
			wantTier:     citations.TierCodeDirect,
			wantCodeID:   ptr(int64(999)),
			wantLinked:   ptr("2 Stat. 30"),
		},
		{
			name:         "multiple alt_abbrs, later entry matches",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:    map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:     map[string]int64{},
			freelawCites: map[string]int64{"5 US 10": 333},
			altAbbrs:     map[string][]string{"U.S.": {"USA", "US"}}, // first misses, second hits
			wantStatus:   citations.StatusLinkedCAP,
			wantTier:     citations.TierCAPFreelawAltSpelling,
			wantCAPID:    ptr(int64(333)),
			wantLinked:   ptr("5 US 10"),
		},
		{
			name:         "nil-volume alt_abbr hit",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Stat.", Page: 30},
			whitelist:    map[string]*citations.WhitelistEntry{"Stat.": {ReporterStandard: &statStd}},
			capCites:     map[string]int64{},
			freelawCites: map[string]int64{"Stat 30": 444},
			altAbbrs:     map[string][]string{"Stat.": {"Stat"}},
			wantStatus:   citations.StatusLinkedCAP,
			wantTier:     citations.TierCAPFreelawAltSpelling,
			wantCAPID:    ptr(int64(444)),
			wantLinked:   ptr("Stat 30"),
		},
		{
			name:         "alt_abbr CAP hit recovers a no_match",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:    map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:     map[string]int64{"5 US 10": 333}, // CAP holds the no-period spelling
			freelawCites: map[string]int64{},
			altAbbrs:     map[string][]string{"U.S.": {"US"}},
			wantStatus:   citations.StatusLinkedCAP,
			wantTier:     citations.TierCAPAltSpelling,
			wantCAPID:    ptr(int64(333)),
			wantLinked:   ptr("5 US 10"),
		},
		{
			// The alternates probe per map, not per alt: CAP is exhausted across
			// every alternate before FreeLaw is consulted, so a later alt's CAP
			// hit beats an earlier alt's FreeLaw hit.
			name:         "alt CAP hit wins over an earlier-alt FreeLaw hit",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:    map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:     map[string]int64{"5 U. S. 10": 333}, // second alt
			freelawCites: map[string]int64{"5 US 10": 444},    // first alt
			altAbbrs:     map[string][]string{"U.S.": {"US", "U. S."}},
			wantStatus:   citations.StatusLinkedCAP,
			wantTier:     citations.TierCAPAltSpelling,
			wantCAPID:    ptr(int64(333)),
			wantLinked:   ptr("5 U. S. 10"),
		},
		{
			// The alt probes sit after both direct probes: a normalized-form
			// FreeLaw hit still beats any alternate-spelling CAP hit.
			name:         "direct FreeLaw-normalized hit wins over alt CAP",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:    map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:     map[string]int64{"5 US 10": 333},
			freelawCites: map[string]int64{"5 U.S. 10": 222},
			altAbbrs:     map[string][]string{"U.S.": {"US"}},
			wantStatus:   citations.StatusLinkedCAP,
			wantTier:     citations.TierCAPFreelaw,
			wantCAPID:    ptr(int64(222)),
			wantLinked:   ptr("5 U.S. 10"),
		},
		{
			// Issue #292: the code reporter is no longer probed under alternate
			// spellings. It never produced a link in the history of the table,
			// and legalhist.code_reporter holds one New York series, so an
			// alternate reporter spelling has nothing there to reach.
			name:         "code reporter is not probed under an alternate spelling",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(2), ReporterAbbr: "Stat.", Page: 30},
			whitelist:    map[string]*citations.WhitelistEntry{"Stat.": {ReporterStandard: &statStd}},
			capCites:     map[string]int64{},
			freelawCites: map[string]int64{},
			altAbbrs:     map[string][]string{"Stat.": {"Statx"}},
			codeCites:    map[string]int64{"2 Statx 30": 999},
			wantStatus:   citations.StatusNoMatch,
			wantTier:     citations.TierUSReporterAbsent,
		},
		{
			name:         "code reporter links on the cleaned cite",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(2), ReporterAbbr: "Stat.", Page: 30},
			whitelist:    map[string]*citations.WhitelistEntry{"Stat.": {ReporterStandard: &statStd}},
			capCites:     map[string]int64{},
			freelawCites: map[string]int64{},
			altAbbrs:     map[string][]string{"Stat.": {"Statx"}},
			codeCites:    map[string]int64{"2 Stat. 30": 111, "2 Statx 30": 222},
			wantStatus:   citations.StatusLinkedCodeReporter,
			wantTier:     citations.TierCodeDirect,
			wantCodeID:   ptr(int64(111)),
			wantLinked:   ptr("2 Stat. 30"),
		},
		{
			// With the code alt-spelling probe gone (#292), the detected form no
			// longer has a code hit to win with, so the volume variant's CAP hit
			// takes the citation. The volumeForms ordering is unchanged: the
			// detected form is still exhausted across every source that is
			// probed before the variant is tried.
			name:       "CAP hit on the volume variant now takes an unprobed alt code cite",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Toth", Page: 123},
			whitelist:  map[string]*citations.WhitelistEntry{"Toth": {ReporterStandard: &tothStd, SingleVol: true}},
			capCites:   map[string]int64{"1 Toth 123": 777}, // variant form only
			altAbbrs:   map[string][]string{"Toth": {"Tothill"}},
			codeCites:  map[string]int64{"Tothill 123": 999}, // detected form, alt spelling
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(777)),
			wantLinked: ptr("1 Toth 123"),
		},
		{
			name:       "nil-volume alt code cite is not probed",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Stat.", Page: 30},
			whitelist:  map[string]*citations.WhitelistEntry{"Stat.": {ReporterStandard: &statStd}},
			capCites:   map[string]int64{},
			altAbbrs:   map[string][]string{"Stat.": {"Stat"}},
			codeCites:  map[string]int64{"Stat 30": 555},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSReporterAbsent,
		},
		{
			// Regression test for #218/#226. The single-volume detector for
			// Aleyn's King's Bench ("Al") also fires on "Ala." in OCR'd text.
			// Now that the detector records the spelling it actually found, the
			// whitelist routes the citation to the Alabama reporter. Previously
			// ReporterAbbr arrived as "Al", so the linker built candidate cites
			// against Aleyn's single volume instead.
			name: "detected spelling routes to its own reporter",
			cite: citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(12), ReporterAbbr: "Ala.", Page: 672},
			whitelist: map[string]*citations.WhitelistEntry{
				"Ala.": {ReporterStandard: &alaStd},
				"Al":   {ReporterStandard: &aleynStd, UK: true},
			},
			capCites:   map[string]int64{"12 Ala. 672": 555},
			erCites:    map[string]citations.ERCase{"Al 672": {ID: "aleyn-false-positive", Cases: 1}},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(555)),
			wantLinked: ptr("12 Ala. 672"),
		},
		{
			// The same routing, but with nothing to link to. The English
			// Reports entry keyed on "Al 672" is exactly the false positive
			// this issue removes: it is reachable only if the citation claims
			// to be a citation to Aleyn.
			name: "detected spelling is not attributed to the detecting single volume",
			cite: citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Ala.", Page: 672},
			whitelist: map[string]*citations.WhitelistEntry{
				"Ala.": {ReporterStandard: &alaStd},
				"Al":   {ReporterStandard: &aleynStd, UK: true},
			},
			erCites:    map[string]citations.ERCase{"Al 672": {ID: "aleyn-false-positive", Cases: 1}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSReporterAbsent,
			wantLinked: nil,
		},
		{
			name:         "alt_abbr path is not consulted for UK reporters",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(1), ReporterAbbr: "Q.B.", Page: 20},
			whitelist:    map[string]*citations.WhitelistEntry{"Q.B.": {ReporterStandard: &qbStd, UK: true}},
			freelawCites: map[string]int64{"1 QB 20": 222}, // would match if alt path ran
			altAbbrs:     map[string][]string{"Q.B.": {"QB"}},
			erCites:      map[string]citations.ERCase{"1 Q.B. 21": {ID: "er-21", Cases: 1}}, // no English Reports match
			wantStatus:   citations.StatusNoMatch,
			wantTier:     citations.TierUKPageAbsent,
			wantLinked:   nil,
		},
		{
			// A single-volume reporter is the same citation with or without a
			// leading volume 1. CAP normalizes everything to a volume, so a
			// volume-less detection needs the variant to reach it.
			name:       "single-volume nil volume links under an explicit volume 1",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Toth", Page: 123},
			whitelist:  map[string]*citations.WhitelistEntry{"Toth": {ReporterStandard: &tothStd, SingleVol: true}},
			capCites:   map[string]int64{"1 Toth 123": 777},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(777)),
			wantLinked: ptr("1 Toth 123"),
		},
		{
			// The other direction: the English Reports store most nominate
			// reporters bare, so a citation written "1 Cro Eliz 5" has to drop
			// the redundant volume to match.
			name:       "single-volume explicit volume 1 links under the bare form",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(1), ReporterAbbr: "Cro Eliz", Page: 5},
			whitelist:  map[string]*citations.WhitelistEntry{"Cro Eliz": {ReporterStandard: &croStd, UK: true, SingleVol: true}},
			erCites:    map[string]citations.ERCase{"Cro Eliz 5": {ID: "er-cro-5", Cases: 1}},
			wantStatus: citations.StatusLinkedEnglishReports,
			wantTier:   citations.TierERDirect,
			wantERID:   ptr("er-cro-5"),
			wantLinked: ptr("Cro Eliz 5"),
		},
		{
			// ...but some English Reports rows do carry the redundant volume
			// ("1 Vern 1"), which is why the variant is needed in both
			// directions rather than just one.
			name:       "single-volume nil volume links to an English Reports cite stored with the redundant 1",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Vern", Page: 12},
			whitelist:  map[string]*citations.WhitelistEntry{"Vern": {ReporterStandard: &vernStd, UK: true, SingleVol: true}},
			erCites:    map[string]citations.ERCase{"1 Vern 12": {ID: "er-vern-12", Cases: 1}},
			wantStatus: citations.StatusLinkedEnglishReports,
			wantTier:   citations.TierERDirect,
			wantERID:   ptr("er-vern-12"),
			wantLinked: ptr("1 Vern 12"),
		},
		{
			// #256: several short decisions routinely share one nominate-reporter
			// page, and the map used to resolve such a cite to whichever row the
			// table scan returned last. 818,290 of 5,330,468 ER links sat on such
			// a cite, at an expected precision of 44.3%.
			name:       "ambiguous English Reports cite does not link",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(2), ReporterAbbr: "Keb", Page: 408},
			whitelist:  map[string]*citations.WhitelistEntry{"Keb": {ReporterStandard: &kebStd, UK: true}},
			erCites:    map[string]citations.ERCase{"2 Keb 408": {Ambiguous: true, Cases: 3}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUKPageAmbiguous,
			// wantERID and wantLinked stay nil: an ambiguous entry carries no ID,
			// and writing its zero value would fail citation_links_er_case_id_fkey
			// on the whole batch.
		},
		{
			// The tier has to distinguish a page the corpus holds but cannot
			// resolve from one it has never seen. Both are no_match; only the
			// first is a candidate for disambiguation work.
			name:       "unambiguous cite in the same volume is still page_absent",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(2), ReporterAbbr: "Keb", Page: 999},
			whitelist:  map[string]*citations.WhitelistEntry{"Keb": {ReporterStandard: &kebStd, UK: true}},
			erCites:    map[string]citations.ERCase{"2 Keb 408": {Ambiguous: true, Cases: 3}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUKPageAbsent,
		},
		{
			// The ambiguity must not short-circuit the volume-form loop: one form
			// colliding is not evidence against the other form linking cleanly.
			name:      "one volume form ambiguous, the other links",
			cite:      citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Cro Eliz", Page: 5},
			whitelist: map[string]*citations.WhitelistEntry{"Cro Eliz": {ReporterStandard: &croStd, UK: true, SingleVol: true}},
			erCites: map[string]citations.ERCase{
				"Cro Eliz 5":   {Ambiguous: true, Cases: 2},
				"1 Cro Eliz 5": {ID: "er-cro-5", Cases: 1},
			},
			wantStatus: citations.StatusLinkedEnglishReports,
			wantTier:   citations.TierERDirect,
			wantERID:   ptr("er-cro-5"),
			wantLinked: ptr("1 Cro Eliz 5"),
		},
		{
			// ...and when the other form is merely absent, the ambiguity is still
			// the most informative thing known about the failure.
			name:       "one volume form ambiguous, the other absent",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Cro Eliz", Page: 5},
			whitelist:  map[string]*citations.WhitelistEntry{"Cro Eliz": {ReporterStandard: &croStd, UK: true, SingleVol: true}},
			erCites:    map[string]citations.ERCase{"Cro Eliz 5": {Ambiguous: true, Cases: 2}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUKPageAmbiguous,
		},
		{
			// Ambiguity never promotes a citation past a tier it did not reach.
			name:       "ambiguous cite in an unknown volume is volume_absent",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(7), ReporterAbbr: "Keb", Page: 408},
			whitelist:  map[string]*citations.WhitelistEntry{"Keb": {ReporterStandard: &kebStd, UK: true}},
			erCites:    map[string]citations.ERCase{"2 Keb 408": {Ambiguous: true, Cases: 3}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUKVolumeAbsent,
		},
		{
			// The alt-spelling probe has to use the variant's volume, not the
			// detected one, or it builds the wrong string.
			name:         "alt spelling is probed under the variant volume too",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Toth", Page: 123},
			whitelist:    map[string]*citations.WhitelistEntry{"Toth": {ReporterStandard: &tothStd, SingleVol: true}},
			freelawCites: map[string]int64{"1 Tothill 123": 555},
			altAbbrs:     map[string][]string{"Toth": {"Tothill"}},
			wantStatus:   citations.StatusLinkedCAP,
			wantTier:     citations.TierCAPFreelawAltSpelling,
			wantCAPID:    ptr(int64(555)),
			wantLinked:   ptr("1 Tothill 123"),
		},
		{
			// The detected form is exhausted across every source before the
			// variant is tried, so a link that exists today can never be
			// rewired to a different source.
			name:       "detected form wins over the volume variant",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Toth", Page: 123},
			whitelist:  map[string]*citations.WhitelistEntry{"Toth": {ReporterStandard: &tothStd, SingleVol: true}},
			capCites:   map[string]int64{"1 Toth 123": 888},
			codeCites:  map[string]int64{"Toth 123": 999},
			wantStatus: citations.StatusLinkedCodeReporter,
			wantTier:   citations.TierCodeDirect,
			wantCodeID: ptr(int64(999)),
			wantLinked: ptr("Toth 123"),
		},
		{
			// Volume 2 is a real volume, not a redundant 1, so there is nothing
			// equivalent to try even on a single-volume reporter.
			name:       "single-volume reporter with volume 2 has no variant",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(2), ReporterAbbr: "Toth", Page: 123},
			whitelist:  map[string]*citations.WhitelistEntry{"Toth": {ReporterStandard: &tothStd, SingleVol: true}},
			capCites:   map[string]int64{"Toth 123": 777, "1 Toth 123": 888},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSVolumeAbsent,
			wantLinked: nil,
		},
		{
			// For a multi-volume reporter "1 U.S. 10" is a real volume 1 and
			// means something different from "U.S. 10". The tier says the
			// citation carried no volume, not that CAP lacks one (#261).
			name:       "multi-volume reporter does not gain a volume 1",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "U.S.", Page: 10},
			whitelist:  map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:   map[string]int64{"1 U.S. 10": 111},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSVolumeMissing,
			wantLinked: nil,
		},
		{
			// The single-volume variant supplies a volume, so a miss on both
			// forms is a genuine volume_absent even though the citation was
			// detected without one.
			name:       "volume-less single-volume citation missing under both forms is volume_absent",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Toth", Page: 123},
			whitelist:  map[string]*citations.WhitelistEntry{"Toth": {ReporterStandard: &tothStd, SingleVol: true}},
			capCites:   map[string]int64{"2 Toth 123": 777},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSVolumeAbsent,
		},
		{
			name:       "volume-less UK citation to a multi-volume reporter is uk_volume_missing",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Q.B.", Page: 20},
			whitelist:  map[string]*citations.WhitelistEntry{"Q.B.": {ReporterStandard: &qbStd, UK: true}},
			erCites:    map[string]citations.ERCase{"9 Q.B. 20": {ID: "er-9", Cases: 1}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUKVolumeMissing,
		},
		{
			name:       "multi-volume reporter does not drop its volume 1",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(1), ReporterAbbr: "U.S.", Page: 10},
			whitelist:  map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:   map[string]int64{"U.S. 10": 111},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSVolumeAbsent,
			wantLinked: nil,
		},
		{
			name:       "not whitelisted is skipped",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "Bogus", Page: 10},
			whitelist:  map[string]*citations.WhitelistEntry{},
			wantStatus: citations.StatusSkippedNotWhitelisted,
		},
		{
			name:       "junk reporter is skipped",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:  map[string]*citations.WhitelistEntry{"U.S.": {Junk: true}},
			wantStatus: citations.StatusSkippedJunk,
		},
		{
			// "13 Eliz. c. 5" detects as volume 13, "Eliz. c.", page 5. The
			// whitelist routes the spelling to a type = 'statute' reporter row,
			// and the linker skips it without probing or recording a tier.
			name:       "statute reporter is skipped",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(13), ReporterAbbr: "Eliz. c.", Page: 5},
			whitelist:  map[string]*citations.WhitelistEntry{"Eliz. c.": {ReporterStandard: ptr("Stat. Eliz."), Statute: true}},
			wantStatus: citations.StatusSkippedStatute,
		},
		{
			// The statute rows carry a UK jurisdiction, which must not send the
			// citation down the English Reports route to a uk_* no_match.
			name:       "statute flag wins over UK routing",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(3), ReporterAbbr: "Will.", Page: 4},
			whitelist:  map[string]*citations.WhitelistEntry{"Will.": {ReporterStandard: ptr("Stat. Will."), UK: true, Statute: true}},
			wantStatus: citations.StatusSkippedStatute,
		},
		{
			// The volume is in CAP and only the page missed — the tier is what
			// makes it countable without a per-reporter query.
			name:       "reporter and volume present, page missed, is us_page_absent",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:  map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:   map[string]int64{"5 U.S. 11": 111}, // same volume, different page
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSPageAbsent,
		},
		{
			// A reporter that renumbers in CAP with no diffvols row for the cited
			// volume: every probe was built on an untranslated volume number, so
			// this outranks the volume and page tiers even though the probed
			// volume happens to exist in CAP.
			name:       "unmapped diffvols volume is us_diffvols_missing",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(7), ReporterAbbr: "Stat.", Page: 30},
			whitelist:  map[string]*citations.WhitelistEntry{"Stat.": {ReporterStandard: &statStd, CAPDifferent: true}},
			diffvols:   map[string]map[int]*citations.DiffVolEntry{"Stat.": {2: {CAPVol: 81, CAPReporter: "Stat."}}},
			capCites:   map[string]int64{"7 Stat. 31": 111},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSDiffVolsMissing,
		},
		{
			// Issue #357. Southard's Reports renumbers into N.J.L. and diffvols
			// covers only its two volumes, so "18 South. 251" (in fact the
			// Southern Reporter) has no translation. Probing it as "18 N.J.L.
			// 251" reaches an unrelated New Jersey case, which must not link.
			name:      "unmapped diffvols volume does not probe CAP under reporter_cap",
			cite:      citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(18), ReporterAbbr: "South.", Page: 251},
			whitelist: map[string]*citations.WhitelistEntry{"South.": {ReporterStandard: &southStd, ReporterCAP: &njlCAP, CAPDifferent: true}},
			diffvols: map[string]map[int]*citations.DiffVolEntry{"South.": {
				1: {CAPVol: 4, CAPReporter: "N.J.L."},
				2: {CAPVol: 5, CAPReporter: "N.J.L."},
			}},
			capCites:     map[string]int64{"18 N.J.L. 251": 111},
			freelawCites: map[string]int64{"18 N.J.L. 251": 222},
			wantStatus:   citations.StatusNoMatch,
			wantTier:     citations.TierUSDiffVolsMissing,
		},
		{
			// A covered volume still links through the translated cite.
			name:      "mapped diffvols volume links through the translated cite",
			cite:      citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(1), ReporterAbbr: "South.", Page: 100},
			whitelist: map[string]*citations.WhitelistEntry{"South.": {ReporterStandard: &southStd, ReporterCAP: &njlCAP, CAPDifferent: true}},
			diffvols: map[string]map[int]*citations.DiffVolEntry{"South.": {
				1: {CAPVol: 4, CAPReporter: "N.J.L."},
			}},
			capCites:   map[string]int64{"4 N.J.L. 100": 111, "1 N.J.L. 100": 333},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("4 N.J.L. 100"),
		},
		{
			// An alternate spelling is probed in its own spelling, so it can still
			// reach the case when the volume has no translation.
			name:      "unmapped diffvols volume still links through an alternate spelling",
			cite:      citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(18), ReporterAbbr: "South.", Page: 251},
			whitelist: map[string]*citations.WhitelistEntry{"South.": {ReporterStandard: &southStd, ReporterCAP: &njlCAP, CAPDifferent: true}},
			diffvols: map[string]map[int]*citations.DiffVolEntry{"South.": {
				1: {CAPVol: 4, CAPReporter: "N.J.L."},
			}},
			altAbbrs:   map[string][]string{"South.": {"Southard"}},
			capCites:   map[string]int64{"18 N.J.L. 251": 111, "18 Southard 251": 444},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPAltSpelling,
			wantCAPID:  ptr(int64(444)),
			wantLinked: ptr("18 Southard 251"),
		},
		{
			// A reporter that renumbers nowhere is untouched: no diffvols rows, so
			// its reporter_cap probe runs as before.
			name:       "reporter without diffvols still probes reporter_cap",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(18), ReporterAbbr: "Hun", Page: 251},
			whitelist:  map[string]*citations.WhitelistEntry{"Hun": {ReporterStandard: &hunStd, ReporterCAP: &nyscCAP}},
			capCites:   map[string]int64{"18 N.Y. Sup. Ct. 251": 555},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(555)),
			wantLinked: ptr("18 N.Y. Sup. Ct. 251"),
		},
		{
			// Issue #359. 89 Ga. 645 belongs to two CAP cases: Reese v. Reese,
			// nine pages, and Summers v. State, a one-page memorandum decision
			// printed in the space it leaves. A citation to the page means the
			// decision that fills it.
			name:       "shared cite links to the longest case",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1900), Volume: ptr(89), ReporterAbbr: "Ga.", Page: 645},
			whitelist:  map[string]*citations.WhitelistEntry{"Ga.": {ReporterStandard: &gaStd}},
			capShared:  map[string][]citations.SharedCase{"89 Ga. 645": {{ID: 111, Pages: 9}, {ID: 222, Pages: 1}}},
			years:      Years{CAP: map[int64]int{111: 1892, 222: 1892}},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPSharedLongest,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("89 Ga. 645"),
		},
		{
			// The loader orders the cases longest first, but the rule does not
			// depend on it.
			name:       "the longest case wins wherever it is listed",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1900), Volume: ptr(89), ReporterAbbr: "Ga.", Page: 645},
			whitelist:  map[string]*citations.WhitelistEntry{"Ga.": {ReporterStandard: &gaStd}},
			capShared:  map[string][]citations.SharedCase{"89 Ga. 645": {{ID: 222, Pages: 1}, {ID: 333, Pages: 2}, {ID: 111, Pages: 9}}},
			years:      Years{CAP: map[int64]int{111: 1892, 222: 1892, 333: 1892}},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPSharedLongest,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("89 Ga. 645"),
		},
		{
			// A table of one-page decisions: nothing in the cite tells them
			// apart, so it is an ambiguity, not a page no case begins on.
			name:       "shared cite with cases of equal length is us_page_ambiguous",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1910), Volume: ptr(61), ReporterAbbr: "Kan.", Page: 859},
			whitelist:  map[string]*citations.WhitelistEntry{"Kan.": {ReporterStandard: &kanStd}},
			capShared:  map[string][]citations.SharedCase{"61 Kan. 859": {{ID: 111, Pages: 1}, {ID: 222, Pages: 1}, {ID: 333, Pages: 1}}},
			years:      Years{CAP: map[int64]int{111: 1900, 222: 1900, 333: 1900}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSPageAmbiguous,
		},
		{
			// Two cases of the longest length among shorter ones are still a tie.
			name:       "a tie for the longest is us_page_ambiguous",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1910), Volume: ptr(61), ReporterAbbr: "Kan.", Page: 859},
			whitelist:  map[string]*citations.WhitelistEntry{"Kan.": {ReporterStandard: &kanStd}},
			capShared:  map[string][]citations.SharedCase{"61 Kan. 859": {{ID: 111, Pages: 3}, {ID: 222, Pages: 3}, {ID: 333, Pages: 1}}},
			years:      Years{CAP: map[int64]int{111: 1900, 222: 1900, 333: 1900}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSPageAmbiguous,
		},
		{
			// Cases whose length CAP does not record all count as 0 pages, so
			// they cannot be told apart either.
			name:       "shared cite with no page counts is us_page_ambiguous",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1910), Volume: ptr(61), ReporterAbbr: "Kan.", Page: 859},
			whitelist:  map[string]*citations.WhitelistEntry{"Kan.": {ReporterStandard: &kanStd}},
			capShared:  map[string][]citations.SharedCase{"61 Kan. 859": {{ID: 111, Pages: 0}, {ID: 222, Pages: 0}}},
			years:      Years{CAP: map[int64]int{111: 1900, 222: 1900}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSPageAmbiguous,
		},
		{
			// The year gate is applied as it is to every other hit, before the
			// length rule: 44 N.Y. 505 is shared with a case of 1978, which a
			// citation of 1890 cannot mean however long it is, so the 1871 case
			// is the longest of those admitted.
			name:       "the longest is chosen among the cases the year gate admits",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1890), Volume: ptr(44), ReporterAbbr: "N.Y.", Page: 505},
			whitelist:  map[string]*citations.WhitelistEntry{"N.Y.": {ReporterStandard: &nyStd}},
			capShared:  map[string][]citations.SharedCase{"44 N.Y. 505": {{ID: 222, Pages: 12}, {ID: 111, Pages: 3}}},
			years:      Years{CAP: map[int64]int{111: 1871, 222: 1978}},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPSharedLongest,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("44 N.Y. 505"),
		},
		{
			// With no citing year the gate admits every case, and the longest
			// of them all is chosen.
			name:       "shared cite without a citing year links to the longest case",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(44), ReporterAbbr: "N.Y.", Page: 505},
			whitelist:  map[string]*citations.WhitelistEntry{"N.Y.": {ReporterStandard: &nyStd}},
			capShared:  map[string][]citations.SharedCase{"44 N.Y. 505": {{ID: 222, Pages: 12}, {ID: 111, Pages: 3}}},
			years:      Years{CAP: map[int64]int{111: 1871, 222: 1978}},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPSharedLongest,
			wantCAPID:  ptr(int64(222)),
			wantLinked: ptr("44 N.Y. 505"),
		},
		{
			// One case refused and two equally long ones admitted is still an
			// ambiguity: the refusal of one case must not be reported as
			// anachronistic.
			name:       "a refused case among several possible ones does not make the cite anachronistic",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1910), Volume: ptr(190), ReporterAbbr: "N.Y.", Page: 536},
			whitelist:  map[string]*citations.WhitelistEntry{"N.Y.": {ReporterStandard: &nyStd}},
			capShared:  map[string][]citations.SharedCase{"190 N.Y. 536": {{ID: 333, Pages: 20}, {ID: 111, Pages: 1}, {ID: 222, Pages: 1}}},
			years:      Years{CAP: map[int64]int{111: 1907, 222: 1907, 333: 1950}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSPageAmbiguous,
		},
		{
			// Every case sharing the cite was decided after the citing document.
			name:       "shared cite with every case too late is us_anachronistic",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1850), Volume: ptr(44), ReporterAbbr: "N.Y.", Page: 505},
			whitelist:  map[string]*citations.WhitelistEntry{"N.Y.": {ReporterStandard: &nyStd}},
			capShared:  map[string][]citations.SharedCase{"44 N.Y. 505": {{ID: 222, Pages: 12}, {ID: 111, Pages: 3}}},
			years:      Years{CAP: map[int64]int{111: 1871, 222: 1978}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSAnachronistic,
		},
		{
			// An untranslated diffvols volume probes some other volume, so a
			// shared cite there is no evidence at all.
			name:       "shared cite under an unmapped diffvols volume is not resolved",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1890), Volume: ptr(7), ReporterAbbr: "Stat.", Page: 30},
			whitelist:  map[string]*citations.WhitelistEntry{"Stat.": {ReporterStandard: &statStd, CAPDifferent: true}},
			diffvols:   map[string]map[int]*citations.DiffVolEntry{"Stat.": {2: {CAPVol: 81, CAPReporter: "Stat."}}},
			capCites:   map[string]int64{"7 Stat. 31": 999},
			capShared:  map[string][]citations.SharedCase{"7 Stat. 30": {{ID: 111, Pages: 9}, {ID: 222, Pages: 1}}},
			years:      Years{CAP: map[int64]int{111: 1800, 222: 1978}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSDiffVolsMissing,
		},
		{
			// Issue #358. Howard's Mississippi Reports has seven volumes, so
			// "10 Howard" is volume_absent under its own reading and is the
			// Supreme Court's Howard.
			name:       "volume_absent falls back to the other reading",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(10), ReporterAbbr: "Howard", Page: 100},
			whitelist:  map[string]*citations.WhitelistEntry{"Howard": howard},
			capCites:   map[string]int64{"5 Howard 100": 111, "10 How. 100": 222},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(222)),
			wantLinked: ptr("10 How. 100"),
		},
		{
			// A volume the spelling's own reporter has links there, and the
			// fallback is never tried.
			name:       "a link under the spelling's own reading is kept",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "Howard", Page: 100},
			whitelist:  map[string]*citations.WhitelistEntry{"Howard": howard},
			capCites:   map[string]int64{"5 Howard 100": 111, "5 How. 100": 222},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("5 Howard 100"),
		},
		{
			// A page miss is no evidence of the wrong reporter: the reporter and
			// the volume were found, so the fallback is not tried.
			name:       "a page miss does not fall back",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "Howard", Page: 100},
			whitelist:  map[string]*citations.WhitelistEntry{"Howard": howard},
			capCites:   map[string]int64{"5 Howard 101": 111, "5 How. 100": 222},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSPageAbsent,
		},
		{
			// When the fallback misses too, the row is the first reading's miss,
			// so its tier, and the stub registry built from it, are unchanged.
			name:       "a fallback that also misses keeps the first reading's tier",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(10), ReporterAbbr: "Howard", Page: 100},
			whitelist:  map[string]*citations.WhitelistEntry{"Howard": howard},
			capCites:   map[string]int64{"5 Howard 100": 111, "10 How. 300": 222},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSVolumeAbsent,
		},
		{
			// A stub reached only through the fallback is not a reason to read
			// the citation as the other reporter: no source holds "How." here,
			// so the fallback would make one.
			name:       "a fallback's stub link does not replace the miss",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(10), ReporterAbbr: "Howard", Page: 100},
			whitelist:  map[string]*citations.WhitelistEntry{"Howard": howard},
			capCites:   map[string]int64{"5 Howard 100": 111},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSVolumeAbsent,
		},
		{
			// "1 Stew. 50" in an 1850 Alabama opinion: Stewart's New Jersey
			// Equity Reports begin in 1877, so the hit there is refused, and
			// Stewart's Alabama Reports is what the citation means.
			name:       "an anachronistic miss falls back",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1850), Volume: ptr(1), ReporterAbbr: "Stew.", Page: 50},
			whitelist:  map[string]*citations.WhitelistEntry{"Stew.": stewart},
			capCites:   map[string]int64{"1 N.J. Eq. 50": 111, "1 Stew. 50": 222},
			years:      Years{CAP: map[int64]int{111: 1877, 222: 1828}},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(222)),
			wantLinked: ptr("1 Stew. 50"),
		},
		{
			// The fallback can cross routes: Denison's Crown Cases has two
			// volumes, so "4 Den." is uk_volume_absent, and Denio's New York
			// Reports is tried on the US route.
			name:       "a UK miss can fall back to a US reporter",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(4), ReporterAbbr: "Den.", Page: 20},
			whitelist:  map[string]*citations.WhitelistEntry{"Den.": den},
			erCites:    map[string]citations.ERCase{"1 Den 20": {ID: "er-1", Cases: 1}},
			capCites:   map[string]int64{"4 Denio 20": 333},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(333)),
			wantLinked: ptr("4 Denio 20"),
		},
		{
			// Issue #331. The Law and Equity Reports share their volume
			// numbers, so an Equity cite under bare "N. J." misses the Law
			// Reports only at the page, and the spelling falls back anyway.
			name:       "a page miss falls back when the spelling allows any miss",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(20), ReporterAbbr: "N. J.", Page: 100},
			whitelist:  map[string]*citations.WhitelistEntry{"N. J.": nj},
			capCites:   map[string]int64{"20 N.J.L. 101": 111, "20 N.J. Eq. 100": 222},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(222)),
			wantLinked: ptr("20 N.J. Eq. 100"),
		},
		{
			name:       "the first reading still wins when both readings hit",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(20), ReporterAbbr: "N. J.", Page: 100},
			whitelist:  map[string]*citations.WhitelistEntry{"N. J.": nj},
			capCites:   map[string]int64{"20 N.J.L. 100": 111, "20 N.J. Eq. 100": 222},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("20 N.J.L. 100"),
		},
		{
			name:       "a page miss in both readings keeps the first reading's tier",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(20), ReporterAbbr: "N. J.", Page: 100},
			whitelist:  map[string]*citations.WhitelistEntry{"N. J.": nj},
			capCites:   map[string]int64{"20 N.J.L. 101": 111, "20 N.J. Eq. 102": 222},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSPageAbsent,
		},
		{
			// Dickens's second volume continues the first's pages, and the
			// English Reports key it by page alone.
			name:       "a paged-through volume is probed by its page",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(2), ReporterAbbr: "Dick.", Page: 500},
			whitelist:  map[string]*citations.WhitelistEntry{"Dick.": dick},
			diffvols:   dickDiffvols,
			erCites:    map[string]citations.ERCase{"Dick 500": {ID: "er-1", Cases: 1}},
			capCites:   map[string]int64{"47 N.J. Eq. 500": 111},
			wantStatus: citations.StatusLinkedEnglishReports,
			wantTier:   citations.TierERDirect,
			wantERID:   ptr("er-1"),
			wantLinked: ptr("Dick 500"),
		},
		{
			// Dickens has no third volume, so "3 Dick." is uk_volume_absent and
			// is read as Dickinson's third volume, 48 N.J. Eq.
			name:       "a volume past the paged run falls back",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(3), ReporterAbbr: "Dick.", Page: 50},
			whitelist:  map[string]*citations.WhitelistEntry{"Dick.": dick},
			diffvols:   dickDiffvols,
			erCites:    map[string]citations.ERCase{"Dick 50": {ID: "er-1", Cases: 1}},
			capCites:   map[string]int64{"48 N.J. Eq. 50": 111},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("48 N.J. Eq. 50"),
		},
		{
			// Issue #401. A New York opinion's "2 Hill 93" is Hill's New York
			// Reports, though S.C. Hill has a volume 2 and a case on page 93.
			name:       "the citing state's reading is tried first",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceJurisdiction: "us:ny", Volume: ptr(2), ReporterAbbr: "Hill", Page: 93},
			whitelist:  map[string]*citations.WhitelistEntry{"Hill": hill},
			diffvols:   hillDiffvols,
			capCites:   map[string]int64{"20 S.C.L. 93": 111, "2 Hill & Den. 93": 222},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(222)),
			wantLinked: ptr("2 Hill & Den. 93"),
		},
		{
			name:       "an opinion of the spelling's own state keeps its reading",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceJurisdiction: "us:sc", Volume: ptr(2), ReporterAbbr: "Hill", Page: 93},
			whitelist:  map[string]*citations.WhitelistEntry{"Hill": hill},
			diffvols:   hillDiffvols,
			capCites:   map[string]int64{"20 S.C.L. 93": 111, "2 Hill & Den. 93": 222},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("20 S.C.L. 93"),
		},
		{
			// A treatise records no citing state.
			name:       "no citing jurisdiction keeps the spelling's own reading",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(2), ReporterAbbr: "Hill", Page: 93},
			whitelist:  map[string]*citations.WhitelistEntry{"Hill": hill},
			diffvols:   hillDiffvols,
			capCites:   map[string]int64{"20 S.C.L. 93": 111, "2 Hill & Den. 93": 222},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("20 S.C.L. 93"),
		},
		{
			// Volumes past S.C. Hill's three reach the New York reading from
			// any citer, through the #358 fallback, now that it probes CAP's
			// spelling.
			name:       "a volume S.C. Hill lacks falls back to Hill & Den.",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "Hill", Page: 10},
			whitelist:  map[string]*citations.WhitelistEntry{"Hill": hill},
			diffvols:   hillDiffvols,
			capCites:   map[string]int64{"20 S.C.L. 93": 111, "5 Hill & Den. 10": 222},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(222)),
			wantLinked: ptr("5 Hill & Den. 10"),
		},
		{
			// A New York pin cite misses under the New York reading on the
			// page, which is no evidence of the wrong reporter, so it is not
			// tried as South Carolina's, where page 95 begins a case.
			name:       "a page miss under the citing state's reading does not fall back",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceJurisdiction: "us:ny", Volume: ptr(2), ReporterAbbr: "Hill", Page: 95},
			whitelist:  map[string]*citations.WhitelistEntry{"Hill": hill},
			diffvols:   hillDiffvols,
			capCites:   map[string]int64{"20 S.C.L. 95": 111, "2 Hill & Den. 93": 222},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSPageAbsent,
		},
		{
			// The spelling's own reading is still the fallback: a New York
			// opinion citing a volume the New York reporter lacks reads it as
			// South Carolina's.
			name:       "the spelling's own reading is the citing state's fallback",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceJurisdiction: "us:ny", Volume: ptr(2), ReporterAbbr: "Hill", Page: 93},
			whitelist:  map[string]*citations.WhitelistEntry{"Hill": hill},
			diffvols:   hillDiffvols,
			capCites:   map[string]int64{"20 S.C.L. 93": 111, "5 Hill & Den. 10": 222},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("20 S.C.L. 93"),
		},
		{
			name:       "UK reporter at another volume is uk_volume_absent",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(1), ReporterAbbr: "Q.B.", Page: 20},
			whitelist:  map[string]*citations.WhitelistEntry{"Q.B.": {ReporterStandard: &qbStd, UK: true}},
			erCites:    map[string]citations.ERCase{"9 Q.B. 20": {ID: "er-9", Cases: 1}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUKVolumeAbsent,
		},
		{
			name:       "UK volume present, page missed, is uk_page_absent",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(1), ReporterAbbr: "Q.B.", Page: 20},
			whitelist:  map[string]*citations.WhitelistEntry{"Q.B.": {ReporterStandard: &qbStd, UK: true}},
			erCites:    map[string]citations.ERCase{"1 Q.B. 21": {ID: "er-1", Cases: 1}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUKPageAbsent,
		},
		{
			// Issue #393. A citation to an interior page of a case -- a pin cite
			// -- is a miss, not a link: page-range matching once resolved it to
			// the case whose span covers the page (#242), and most of those links
			// were to the wrong case. 17 Mass. 479 is inside Foster, Executors,
			// which begins at 478, and it stays us_page_absent.
			name:       "CAP pin cite to an interior page is us_page_absent, not a link",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(17), ReporterAbbr: "Mass.", Page: 479},
			whitelist:  map[string]*citations.WhitelistEntry{"Mass.": {ReporterStandard: &massStd}},
			capCites:   map[string]int64{"17 Mass. 478": 478, "17 Mass. 591": 591},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSPageAbsent,
		},
		{
			name:       "English Reports pin cite to an interior page is uk_page_absent, not a link",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(1), ReporterAbbr: "Q.B.", Page: 23},
			whitelist:  map[string]*citations.WhitelistEntry{"Q.B.": {ReporterStandard: &qbStd, UK: true}},
			erCites:    map[string]citations.ERCase{"1 Q.B. 20": {ID: "er-20", Cases: 1}, "1 Q.B. 30": {ID: "er-30", Cases: 1}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUKPageAbsent,
		},
		{
			// A reporter that is not single_vol must NOT have a volume guessed for
			// it: 2.9M no_match citations carry no volume at all (#261), and
			// resolving those against volume 1 would be a fabricated link. The
			// tier is volume_missing rather than volume_absent because no probe
			// carried a volume at all, which is #261's distinction.
			name:       "volume-less cite to a multi-volume reporter is not resolved against volume 1",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Mass.", Page: 479},
			whitelist:  map[string]*citations.WhitelistEntry{"Mass.": {ReporterStandard: &massStd}},
			capCites:   map[string]int64{"1 Mass. 470": 1470},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSVolumeMissing,
		},
		{
			// The reporter renumbers in CAP but no diffvols row covers volume 7, so
			// every probe carries an untranslated volume. Volume 7 of the CAP
			// reporter exists, but the miss is reported as the diffvols gap rather
			// than as a page tier, because how far the untranslated probes got says
			// nothing about the citation.
			name:       "diffvols gap is reported ahead of the page tiers",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(7), ReporterAbbr: "Stat.", Page: 33},
			whitelist:  map[string]*citations.WhitelistEntry{"Stat.": {ReporterStandard: &statStd, CAPDifferent: true}},
			diffvols:   map[string]map[int]*citations.DiffVolEntry{"Stat.": {2: {CAPVol: 81, CAPReporter: "Stat."}}},
			capCites:   map[string]int64{"7 Stat. 30": 111},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSDiffVolsMissing,
		},
		{
			// Issue #290. "Am. Dec." carried the alternate "A.D.", which is itself
			// another reporter. An alternate's reporter and volume are not this
			// citation's, so they must not be counted as how far the cascade got.
			// This was us_page_absent before the fix, which claimed CAP holds
			// volume 10 of Am. Dec. when what it holds is volume 10 of A.D. The
			// colliding pair is fed directly; the loader itself no longer
			// produces it (issue #289).
			name:       "tier does not credit an alternate spelling's reporter",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(10), ReporterAbbr: "Am. Dec.", Page: 999},
			whitelist:  map[string]*citations.WhitelistEntry{"Am. Dec.": {ReporterStandard: &amDecStd}},
			altAbbrs:   map[string][]string{"Am. Dec.": {"A.D."}},
			capCites:   map[string]int64{"10 A.D. 100": 900},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSReporterAbsent,
		},
		{
			// An alternate that is a spelling of this reporter, not another
			// reporter's name (issue #289), is still probed against the exact
			// maps, which is the whole point of keeping alternates: only the
			// tier ladder was withdrawn.
			name:       "alternate spelling still links on an exact hit",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(10), ReporterAbbr: "Serg. & Rawl.", Page: 100},
			whitelist:  map[string]*citations.WhitelistEntry{"Serg. & Rawl.": {ReporterStandard: &sergStd}},
			altAbbrs:   map[string][]string{"Serg. & Rawl.": {"Serg. & Rawle"}},
			capCites:   map[string]int64{"10 Serg. & Rawle 100": 900},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPAltSpelling,
			wantCAPID:  ptr(int64(900)),
			wantLinked: ptr("10 Serg. & Rawle 100"),
		},
		{
			// Issues #248 and #533. No US source holds the American Bankruptcy
			// Reports, so the failure would be us_reporter_absent, and the
			// cascade makes the stub and links the citation to it under its
			// own status.
			name:       "a stub is made for a citation whose reporter no US source holds",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(4), ReporterAbbr: "Am. B. R.", Page: 1},
			whitelist:  map[string]*citations.WhitelistEntry{"Am. B. R.": {ReporterStandard: &abrStd}},
			wantStatus: citations.StatusLinkedStub,
			wantTier:   citations.TierStubDirect,
			wantLinked: ptr("4 A.B.R. 1"),
			wantStub:   ptr("4 A.B.R. 1"),
			wantMade:   &citations.StubCase{Cite: "4 A.B.R. 1", ReporterStandard: "A.B.R.", Volume: ptr(4), Page: 1},
		},
		{
			name:       "a stub is made for a citation whose reporter the English Reports do not hold",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(34), ReporterAbbr: "L. T.", Page: 100},
			whitelist:  map[string]*citations.WhitelistEntry{"L. T.": {ReporterStandard: &ltStd, UK: true}},
			wantStatus: citations.StatusLinkedStub,
			wantTier:   citations.TierStubDirect,
			wantLinked: ptr("34 L.T. 100"),
			wantStub:   ptr("34 L.T. 100"),
			wantMade:   &citations.StubCase{Cite: "34 L.T. 100", ReporterStandard: "L.T.", Volume: ptr(34), Page: 100},
		},
		{
			// A stub is made only when the failure would be reporter_absent.
			// Here CAP holds another volume of the reporter, so the miss is
			// us_volume_absent -- a coverage gap in a source we have -- and no
			// stub may claim it.
			name:       "no stub is made when a source holds the reporter",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(4), ReporterAbbr: "Am. B. R.", Page: 1},
			whitelist:  map[string]*citations.WhitelistEntry{"Am. B. R.": {ReporterStandard: &abrStd}},
			capCites:   map[string]int64{"3 A.B.R. 99": 5},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSVolumeAbsent,
		},
		{
			name:       "no stub is made when the English Reports hold the reporter",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(34), ReporterAbbr: "L. T.", Page: 100},
			whitelist:  map[string]*citations.WhitelistEntry{"L. T.": {ReporterStandard: &ltStd, UK: true}},
			erCites:    map[string]citations.ERCase{"1 L.T. 5": {ID: "er-lt", Cases: 1}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUKVolumeAbsent,
		},
		{
			// The failure tiers are read off the standard forms alone (issue
			// #290), so a reporter a source holds only under an alternate
			// spelling reports reporter_absent for a citation the alternate
			// probes missed. That is a miss in a reporter a source holds, and
			// gets no stub.
			name:       "no stub is made when a source holds the reporter under an alternate spelling",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(4), ReporterAbbr: "Am. B. R.", Page: 1},
			whitelist:  map[string]*citations.WhitelistEntry{"Am. B. R.": {ReporterStandard: &abrStd}},
			altAbbrs:   map[string][]string{"A.B.R.": {"Am. Bankr. R."}},
			capCites:   map[string]int64{"3 Am. Bankr. R. 99": 5},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSReporterAbsent,
		},
		{
			// A reporter CAP renumbers, cited at a volume reporters_diffvols
			// has no row for: the probes were built on an untranslated volume,
			// which is a gap in that table and not a reporter no one holds.
			name:       "no stub is made for a volume whose translation is missing",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(9), ReporterAbbr: "Am. B. R.", Page: 1},
			whitelist:  map[string]*citations.WhitelistEntry{"Am. B. R.": {ReporterStandard: &abrStd, CAPDifferent: true}},
			diffvols:   map[string]map[int]*citations.DiffVolEntry{"A.B.R.": {1: {CAPVol: 40, CAPReporter: "F."}}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSReporterAbsent,
		},
		{
			// A citation with no page names no case.
			name:       "no stub is made for a citation without a page",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(34), ReporterAbbr: "L. T.", Page: 0},
			whitelist:  map[string]*citations.WhitelistEntry{"L. T.": {ReporterStandard: &ltStd, UK: true}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUKReporterAbsent,
		},
		{
			// A real case always outranks a stub: a stub is looked for after
			// every source has missed.
			name:       "exact CAP hit wins over a stub for the same string",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:  map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:   map[string]int64{"5 U.S. 10": 111},
			namedStubs: map[string]struct{}{"5 U.S. 10": {}},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("5 U.S. 10"),
		},
		{
			// A stub someone identified is in the registry already, so the
			// link is to it and nothing is made.
			name:       "an identified stub is linked to, not made again",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(34), ReporterAbbr: "L. T.", Page: 100},
			whitelist:  map[string]*citations.WhitelistEntry{"L. T.": {ReporterStandard: &ltStd, UK: true}},
			namedStubs: map[string]struct{}{"34 L.T. 100": {}},
			wantStatus: citations.StatusLinkedStub,
			wantTier:   citations.TierStubDirect,
			wantLinked: ptr("34 L.T. 100"),
			wantStub:   ptr("34 L.T. 100"),
		},
		{
			// A single-volume reporter's stub is keyed under volume 1, so the
			// volume-less detected form and the volume-1 form are one case,
			// as they are when the cascade probes CAP.
			name:       "single-volume reporter's stub is keyed under volume 1",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Toth", Page: 123},
			whitelist:  map[string]*citations.WhitelistEntry{"Toth": {ReporterStandard: &tothStd, SingleVol: true}},
			wantStatus: citations.StatusLinkedStub,
			wantTier:   citations.TierStubDirect,
			wantLinked: ptr("1 Toth 123"),
			wantStub:   ptr("1 Toth 123"),
			wantMade:   &citations.StubCase{Cite: "1 Toth 123", ReporterStandard: "Toth", Volume: ptr(1), Page: 123},
		},
		{
			// A volume-less citation to a multi-volume reporter identifies no
			// case: no volume is guessed, and no stub is made.
			name:       "volume-less cite to a multi-volume reporter gets no stub",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "L. T.", Page: 100},
			whitelist:  map[string]*citations.WhitelistEntry{"L. T.": {ReporterStandard: &ltStd, UK: true}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUKReporterAbsent,
		},
		{
			// Issue #312. K.B. is cited by year and its volumes restart every
			// year, so the cite string carries the year and the stub is keyed
			// on it: "[1905] 2 K.B. 1" is one case, "[1906] 2 K.B. 1" another.
			name:       "year-cited reporter keys its stub on the year",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Year: ptr(1905), Volume: ptr(2), ReporterAbbr: "K. B.", Page: 1},
			whitelist:  map[string]*citations.WhitelistEntry{"K. B.": {ReporterStandard: &kbStd, UK: true, CitedByYearFrom: 1901}},
			wantStatus: citations.StatusLinkedStub,
			wantTier:   citations.TierStubDirect,
			wantLinked: ptr("[1905] 2 K.B. 1"),
			wantStub:   ptr("[1905] 2 K.B. 1"),
			wantMade:   &citations.StubCase{Cite: "[1905] 2 K.B. 1", ReporterStandard: "K.B.", VolYear: ptr(1905), Volume: ptr(2), Page: 1},
		},
		{
			// A citation by year alone, "[1905] K.B. 22": the year is the
			// whole key.
			name:       "year-cited reporter with no volume keys its stub on the year alone",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Year: ptr(1905), ReporterAbbr: "K. B.", Page: 22},
			whitelist:  map[string]*citations.WhitelistEntry{"K. B.": {ReporterStandard: &kbStd, UK: true, CitedByYearFrom: 1901}},
			wantStatus: citations.StatusLinkedStub,
			wantTier:   citations.TierStubDirect,
			wantLinked: ptr("[1905] K.B. 22"),
			wantStub:   ptr("[1905] K.B. 22"),
			wantMade:   &citations.StubCase{Cite: "[1905] K.B. 22", ReporterStandard: "K.B.", VolYear: ptr(1905), Page: 22},
		},
		{
			// The same citation detected without its year keeps the plain
			// string, which collapses across the years: a stub with no
			// vol_year.
			name:       "year-cited reporter without a year keeps the plain string",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(2), ReporterAbbr: "K. B.", Page: 1},
			whitelist:  map[string]*citations.WhitelistEntry{"K. B.": {ReporterStandard: &kbStd, UK: true, CitedByYearFrom: 1901}},
			wantStatus: citations.StatusLinkedStub,
			wantTier:   citations.TierStubDirect,
			wantLinked: ptr("2 K.B. 1"),
			wantStub:   ptr("2 K.B. 1"),
			wantMade:   &citations.StubCase{Cite: "2 K.B. 1", ReporterStandard: "K.B.", Volume: ptr(2), Page: 1},
		},
		{
			// On a volume-cited reporter a year is decoration -- "(1880) 34 L.T.
			// 100" -- and must not split the case's citations from the year-less
			// ones.
			name:       "year is ignored for a reporter not cited by year",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Year: ptr(1880), Volume: ptr(34), ReporterAbbr: "L. T.", Page: 100},
			whitelist:  map[string]*citations.WhitelistEntry{"L. T.": {ReporterStandard: &ltStd, UK: true}},
			wantStatus: citations.StatusLinkedStub,
			wantTier:   citations.TierStubDirect,
			wantLinked: ptr("34 L.T. 100"),
			wantStub:   ptr("34 L.T. 100"),
			wantMade:   &citations.StubCase{Cite: "34 L.T. 100", ReporterStandard: "L.T.", Volume: ptr(34), Page: 100},
		},
		{
			// Issue #314. "Q. B." is both the English Reports' Queen's Bench
			// (1841-1852, volume-cited) and the Law Reports' Q.B. (1891 on,
			// cited by year), on one row with cited_by_year_from = 1891. A
			// year-bearing citation must not reach the 1842 volume: the year
			// stays on the reporter, so the index knows no such reporter, and
			// the citation is reporter_absent and gets a stub.
			name:       "year-cited continuation does not reach the volume-cited series",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Year: ptr(1895), Volume: ptr(2), ReporterAbbr: "Q. B.", Page: 1},
			whitelist:  map[string]*citations.WhitelistEntry{"Q. B.": {ReporterStandard: &qbStd, UK: true, CitedByYearFrom: 1891}},
			erCites:    map[string]citations.ERCase{"2 Q.B. 1": {ID: "er-1842", Cases: 1}},
			wantStatus: citations.StatusLinkedStub,
			wantTier:   citations.TierStubDirect,
			wantLinked: ptr("[1895] 2 Q.B. 1"),
			wantStub:   ptr("[1895] 2 Q.B. 1"),
			wantMade:   &citations.StubCase{Cite: "[1895] 2 Q.B. 1", ReporterStandard: "Q.B.", VolYear: ptr(1895), Volume: ptr(2), Page: 1},
		},
		{
			// The same row, a year before the continuation: the volume-cited
			// series, linked as before.
			name:       "year before cited_by_year_from links to the volume-cited series",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Year: ptr(1845), Volume: ptr(2), ReporterAbbr: "Q. B.", Page: 1},
			whitelist:  map[string]*citations.WhitelistEntry{"Q. B.": {ReporterStandard: &qbStd, UK: true, CitedByYearFrom: 1891}},
			erCites:    map[string]citations.ERCase{"2 Q.B. 1": {ID: "er-1842", Cases: 1}},
			wantStatus: citations.StatusLinkedEnglishReports,
			wantTier:   citations.TierERDirect,
			wantERID:   ptr("er-1842"),
			wantLinked: ptr("2 Q.B. 1"),
		},
		{
			// A stub is keyed on the standard form, never the CAP spelling or
			// a translated volume: a reporter with reporter_cap set builds a
			// different normalized string, and the stub takes the cleaned one.
			name:       "a stub takes the standard form, not the CAP spelling",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(4), ReporterAbbr: "Am. B. R.", Page: 1},
			whitelist:  map[string]*citations.WhitelistEntry{"Am. B. R.": {ReporterStandard: &abrStd, ReporterCAP: ptr("Am. Bankr. Rep.")}},
			wantStatus: citations.StatusLinkedStub,
			wantTier:   citations.TierStubDirect,
			wantLinked: ptr("4 A.B.R. 1"),
			wantStub:   ptr("4 A.B.R. 1"),
			wantMade:   &citations.StubCase{Cite: "4 A.B.R. 1", ReporterStandard: "A.B.R.", Volume: ptr(4), Page: 1},
		},
		{
			// Issue #319: a treatise cannot cite a case decided after it was
			// published, so an exact hit on one is a wrong link.
			name:       "CAP hit on a case decided after the treatise is us_anachronistic",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1850), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:  map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:   map[string]int64{"5 U.S. 10": 111},
			years:      Years{CAP: map[int64]int{111: 1851}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSAnachronistic,
		},
		{
			// The book could have gone to press after the decision.
			name:       "CAP hit on a case decided the year the treatise was published links",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1850), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:  map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:   map[string]int64{"5 U.S. 10": 111},
			years:      Years{CAP: map[int64]int{111: 1850}},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("5 U.S. 10"),
		},
		{
			name:       "citation with no source year never refuses a link",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:  map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:   map[string]int64{"5 U.S. 10": 111},
			years:      Years{CAP: map[int64]int{111: 1900}},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("5 U.S. 10"),
		},
		{
			// An opinion's headnotes carry its own parallel cites, and the case
			// is of the same year as itself, so the link is admitted; the
			// reader of the CAP ledger filters self-citations, the linker does
			// not refuse them (issue #74).
			name:       "same-year hit, such as a case citing itself, links",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1851), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:  map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:   map[string]int64{"5 U.S. 10": 111},
			years:      Years{CAP: map[int64]int{111: 1851}},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("5 U.S. 10"),
		},
		{
			name:       "case with no year never refuses a link",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1850), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:  map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:   map[string]int64{"5 U.S. 10": 111},
			years:      Years{CAP: map[int64]int{}},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(111)),
			wantLinked: ptr("5 U.S. 10"),
		},
		{
			// A refusal is passed over rather than returned on, so the rest of
			// the cascade can still reach a case of the right date.
			name:         "refused CAP hit, FreeLaw reaches a case of the right date",
			cite:         citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1850), Volume: ptr(5), ReporterAbbr: "U.S.", Page: 10},
			whitelist:    map[string]*citations.WhitelistEntry{"U.S.": {ReporterStandard: &usStd}},
			capCites:     map[string]int64{"5 U.S. 10": 111},
			freelawCites: map[string]int64{"5 U.S. 10": 222},
			years:        Years{CAP: map[int64]int{111: 1900, 222: 1849}},
			wantStatus:   citations.StatusLinkedCAP,
			wantTier:     citations.TierCAPFreelaw,
			wantCAPID:    ptr(int64(222)),
			wantLinked:   ptr("5 U.S. 10"),
		},
		{
			name:       "refused hit on the detected volume form, the variant links",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1850), Volume: nil, ReporterAbbr: "Toth", Page: 123},
			whitelist:  map[string]*citations.WhitelistEntry{"Toth": {ReporterStandard: &tothStd, SingleVol: true}},
			capCites:   map[string]int64{"Toth 123": 776, "1 Toth 123": 777},
			years:      Years{CAP: map[int64]int{776: 1900, 777: 1840}},
			wantStatus: citations.StatusLinkedCAP,
			wantTier:   citations.TierCAPDirect,
			wantCAPID:  ptr(int64(777)),
			wantLinked: ptr("1 Toth 123"),
		},
		{
			name:       "code reporter hit on a later case is us_anachronistic",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1850), Volume: ptr(2), ReporterAbbr: "Stat.", Page: 30},
			whitelist:  map[string]*citations.WhitelistEntry{"Stat.": {ReporterStandard: &statStd}},
			codeCites:  map[string]int64{"2 Stat. 30": 999},
			years:      Years{Code: map[int64]int{999: 1851}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUSAnachronistic,
		},
		{
			name:       "English Reports hit on a later case is uk_anachronistic",
			cite:       citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1850), Volume: ptr(1), ReporterAbbr: "Q.B.", Page: 20},
			whitelist:  map[string]*citations.WhitelistEntry{"Q.B.": {ReporterStandard: &qbStd, UK: true}},
			erCites:    map[string]citations.ERCase{"1 Q.B. 20": {ID: "er-20", Cases: 1}},
			years:      Years{ER: map[string]int{"er-20": 1851}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUKAnachronistic,
		},
		{
			// One form found a single case and only its date ruled it out, which
			// says more than the other form's collision does.
			name:      "refused hit outranks an ambiguous volume form",
			cite:      citations.UnlinkedCitation{ID: uuid.New(), SourceYear: ptr(1850), Volume: nil, ReporterAbbr: "Cro Eliz", Page: 5},
			whitelist: map[string]*citations.WhitelistEntry{"Cro Eliz": {ReporterStandard: &croStd, UK: true, SingleVol: true}},
			erCites: map[string]citations.ERCase{
				"Cro Eliz 5":   {Ambiguous: true, Cases: 2},
				"1 Cro Eliz 5": {ID: "er-cro-5", Cases: 1},
			},
			years:      Years{ER: map[string]int{"er-cro-5": 1900}},
			wantStatus: citations.StatusNoMatch,
			wantTier:   citations.TierUKAnachronistic,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			tables := NewTables(tt.whitelist, tt.diffvols, tt.capCites, tt.capShared, tt.freelawCites, tt.altAbbrs, tt.codeCites, tt.erCites, tt.namedStubs, tt.years)
			got := linkCitation(&tt.cite, tables)

			assert.Equal(t, tt.wantStatus, got.Status)
			assert.Equal(t, tt.wantTier, got.MatchTier)
			assert.Equal(t, tt.cite.ID, got.CitationID)

			if tt.wantCAPID == nil {
				assert.Nil(t, got.CAPCaseID)
			} else {
				if assert.NotNil(t, got.CAPCaseID) {
					assert.Equal(t, *tt.wantCAPID, *got.CAPCaseID)
				}
			}

			if tt.wantCodeID == nil {
				assert.Nil(t, got.CodeReporterID)
			} else {
				if assert.NotNil(t, got.CodeReporterID) {
					assert.Equal(t, *tt.wantCodeID, *got.CodeReporterID)
				}
			}

			if tt.wantERID == nil {
				assert.Nil(t, got.ERCaseID)
			} else {
				if assert.NotNil(t, got.ERCaseID) {
					assert.Equal(t, *tt.wantERID, *got.ERCaseID)
				}
			}

			if tt.wantLinked == nil {
				assert.Nil(t, got.CiteLinked)
			} else {
				if assert.NotNil(t, got.CiteLinked) {
					assert.Equal(t, *tt.wantLinked, *got.CiteLinked)
				}
			}

			if tt.wantStub == nil {
				assert.Nil(t, got.StubCite)
			} else {
				if assert.NotNil(t, got.StubCite) {
					assert.Equal(t, *tt.wantStub, *got.StubCite)
				}
			}
			assert.Equal(t, tt.wantMade, got.Stub)
		})
	}
}

func TestVolumeForms(t *testing.T) {
	std := "Toth"
	single := &citations.WhitelistEntry{ReporterStandard: &std, SingleVol: true}
	multi := &citations.WhitelistEntry{ReporterStandard: &std}
	paged := &citations.WhitelistEntry{ReporterStandard: &std, SingleVol: true, PagedVolumes: 2}

	tests := []struct {
		name    string
		volume  *int
		entry   *citations.WhitelistEntry
		wantLen int
		wantVar *int // volume of the variant, when there is one
	}{
		{"single-vol nil volume gains a 1", nil, single, 2, ptr(1)},
		{"single-vol volume 1 loses it", ptr(1), single, 2, nil},
		{"single-vol volume 2 has no variant", ptr(2), single, 1, nil},
		{"multi-vol nil volume has no variant", nil, multi, 1, nil},
		{"multi-vol volume 1 has no variant", ptr(1), multi, 1, nil},
		{"paged nil volume gains a 1, then each later volume", nil, paged, 3, ptr(1)},
		{"paged volume 1 loses it", ptr(1), paged, 2, nil},
		{"paged volume 2 loses it", ptr(2), paged, 2, nil},
		{"volume past the paged run has no variant", ptr(3), paged, 1, nil},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := &citations.UnlinkedCitation{ID: uuid.New(), Volume: tt.volume, ReporterAbbr: "Toth", Page: 123}
			forms := volumeForms(c, tt.entry)

			require.Len(t, forms, tt.wantLen)
			assert.Same(t, c, forms[0], "the detected citation must be probed first")

			if tt.wantLen == 1 {
				return
			}
			if tt.wantVar == nil {
				assert.Nil(t, forms[1].Volume)
			} else if assert.NotNil(t, forms[1].Volume) {
				assert.Equal(t, *tt.wantVar, *forms[1].Volume)
			}
			// A citation with no volume, of reports paged straight through,
			// is also tried under each later volume (issue #459).
			for i := 2; i < len(forms); i++ {
				if assert.NotNil(t, forms[i].Volume) {
					assert.Equal(t, i, *forms[i].Volume)
				}
			}
			// The variant is a copy: the original must not be mutated.
			assert.Equal(t, tt.volume, c.Volume)
		})
	}
}

// TestVolumeVariantRecordsDetectedForm checks that when the variant is what
// matched, cite_linked reports the string that actually hit while cite_cleaned
// and cite_normalized still describe the citation as it was detected.
func TestVolumeVariantRecordsDetectedForm(t *testing.T) {
	std := "Toth"
	c := &citations.UnlinkedCitation{ID: uuid.New(), Volume: nil, ReporterAbbr: "Toth", Page: 123}
	whitelist := map[string]*citations.WhitelistEntry{"Toth": {ReporterStandard: &std, SingleVol: true}}

	tables := NewTables(whitelist, map[string]map[int]*citations.DiffVolEntry{},
		map[string]int64{"1 Toth 123": 777}, nil, nil, nil, nil, nil, nil, Years{})
	got := linkCitation(c, tables)

	assert.Equal(t, citations.StatusLinkedCAP, got.Status)
	if assert.NotNil(t, got.CiteLinked) {
		assert.Equal(t, "1 Toth 123", *got.CiteLinked, "cite_linked is the form that matched")
	}
	if assert.NotNil(t, got.CiteCleaned) {
		assert.Equal(t, "Toth 123", *got.CiteCleaned, "cite_cleaned stays the detected form")
	}
	if assert.NotNil(t, got.CiteNormalized) {
		assert.Equal(t, "Toth 123", *got.CiteNormalized, "cite_normalized stays the detected form")
	}
}

// TestYearPrefix pins the two conditions on the year: the reporter must be
// cited by year, and the citation must carry one.
func TestYearPrefix(t *testing.T) {
	std := "K.B."
	flagged := &citations.WhitelistEntry{ReporterStandard: &std, CitedByYearFrom: 1901}
	plain := &citations.WhitelistEntry{ReporterStandard: &std}
	withYear := &citations.UnlinkedCitation{Year: ptr(1905), Volume: ptr(2), Page: 1}
	noYear := &citations.UnlinkedCitation{Volume: ptr(2), Page: 1}
	noVolume := &citations.UnlinkedCitation{Year: ptr(1905), Page: 22}

	assert.Equal(t, "[1905] 2 K.B. 1", buildStandardCite(withYear, flagged))
	assert.Equal(t, "2 K.B. 1", buildStandardCite(noYear, flagged))
	assert.Equal(t, "2 K.B. 1", buildStandardCite(withYear, plain))
	assert.Equal(t, "[1905] K.B. 22", buildStandardCite(noVolume, flagged))
	assert.Equal(t, "[1905] 2 K.B. 1", buildCAPCite(withYear, flagged, nil))

	// One row for a volume-cited series and its year-cited continuation: a
	// year before cited_by_year_from is decoration and stays out of the string.
	qb := "QB"
	mixed := &citations.WhitelistEntry{ReporterStandard: &qb, CitedByYearFrom: 1891}
	assert.Equal(t, "7 QB 100", buildStandardCite(&citations.UnlinkedCitation{Year: ptr(1845), Volume: ptr(7), Page: 100}, mixed))
	assert.Equal(t, "[1895] 2 QB 1", buildStandardCite(&citations.UnlinkedCitation{Year: ptr(1895), Volume: ptr(2), Page: 1}, mixed))
}
