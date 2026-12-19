package citations

import (
	"context"
	"errors"
	"os"
	"slices"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// These tests exercise the real SQL in LinkerDBStore against a live Postgres.
// They are skipped unless LAW_TEST_DBSTR points at a throwaway database the test
// is free to create/drop tables in (NOT a production DSN). CI has no database, so
// these are a no-op there; run them locally against a disposable container, e.g.:
//
//	docker run -d --name lm-linker-test -e POSTGRES_PASSWORD=test \
//	    -e POSTGRES_DB=lawtest -p 55432:5432 postgres:17
//	LAW_TEST_DBSTR='postgres://postgres:test@localhost:55432/lawtest' go test ./go/citations/ -run Integration -v
//
// The integration tests of every package share that one database and each
// drops and rebuilds the schemas it needs, so more than one package at a time
// must run one package at a time: go test -p 1 ./... (go/sources rebuilds the
// cap schema too).
func newTestStore(t *testing.T) *LinkerDBStore {
	t.Helper()
	dsn := os.Getenv("LAW_TEST_DBSTR")
	if dsn == "" {
		t.Skip("LAW_TEST_DBSTR not set; skipping DB integration test")
	}
	ctx := context.Background()
	pool, err := pgxpool.New(ctx, dsn)
	require.NoError(t, err)
	t.Cleanup(pool.Close)

	// Build the minimal slice of the moml_citations schema the linker touches.
	// Drop first so each run starts clean.
	setup := []string{
		`DROP SCHEMA IF EXISTS moml_citations CASCADE`,
		`CREATE SCHEMA moml_citations`,
		// The corpus store dates each citation by its volume before it streams.
		`DROP SCHEMA IF EXISTS moml CASCADE`,
		`CREATE SCHEMA moml`,
		`CREATE TABLE moml.volumes (psmid text PRIMARY KEY, year integer, bibliographicid text)`,
		`INSERT INTO moml.volumes VALUES ('treatise', 1850, 'b-us'), ('undated', NULL, 'b-none'), ('british', 1860, 'b-uk-copy')`,
		// The corpus store marks the citations of British treatises (issue
		// #461): a copy is British when the edition it is a copy of is.
		`CREATE TABLE moml.editions (bibliographicid text PRIMARY KEY, copy_of text)`,
		`INSERT INTO moml.editions VALUES ('b-us', NULL), ('b-none', NULL), ('b-uk', NULL), ('b-uk-copy', 'b-uk')`,
		`CREATE TABLE moml.treatises (bibliographicid text PRIMARY KEY, jurisdiction text)`,
		`INSERT INTO moml.treatises VALUES ('b-us', 'US'), ('b-uk', 'UK')`,
		`CREATE TABLE moml_citations.citations_unlinked (
			id uuid PRIMARY KEY,
			moml_treatise text NOT NULL,
			moml_page text NOT NULL,
			raw text NOT NULL,
			volume integer,
			reporter_abbr text NOT NULL,
			page integer NOT NULL,
			created_at timestamp without time zone NOT NULL DEFAULT now(),
			year integer,
			case_name text,
			case_name_source text
		)`,
		`CREATE TABLE moml_citations.citation_links (
			citation_id uuid PRIMARY KEY,
			status text NOT NULL,
			match_tier text,
			cap_case_id bigint,
			code_reporter_id bigint,
			er_case_id text,
			cite_cleaned text,
			cite_normalized text,
			cite_linked text,
			created_at timestamp with time zone DEFAULT now() NOT NULL,
			stub_cite text,
			name_check text,
			reporter_standard text,
			stub_candidate text
		)`,
	}
	for _, stmt := range setup {
		_, err := pool.Exec(ctx, stmt)
		require.NoError(t, err, "setup: %s", stmt)
	}
	return &LinkerDBStore{DB: pool}
}

func seedUnlinked(t *testing.T, s *LinkerDBStore, id uuid.UUID, vol *int) {
	t.Helper()
	_, err := s.DB.Exec(context.Background(),
		`INSERT INTO moml_citations.citations_unlinked (id, moml_treatise, moml_page, raw, volume, reporter_abbr, page)
		 VALUES ($1, 'treatise', 'p1', 'raw cite', $2, 'U.S.', 10)`, id, vol)
	require.NoError(t, err)
}

func TestStreamUnprocessedCitationsIntegration(t *testing.T) {
	s := newTestStore(t)
	ctx := context.Background()

	// 10 unlinked citations; mark 3 of them already processed in citation_links.
	all := make([]uuid.UUID, 10)
	for i := range all {
		all[i] = uuid.New()
		v := i
		seedUnlinked(t, s, all[i], &v)
	}
	processed := map[uuid.UUID]bool{all[0]: true, all[4]: true, all[9]: true}
	for id := range processed {
		_, err := s.DB.Exec(ctx,
			`INSERT INTO moml_citations.citation_links (citation_id, status) VALUES ($1, 'no_match')`, id)
		require.NoError(t, err)
	}

	// One more from a volume with no year, so SourceYear's nil case is seen.
	undated := uuid.New()
	_, err := s.DB.Exec(ctx,
		`INSERT INTO moml_citations.citations_unlinked (id, moml_treatise, moml_page, raw, volume, reporter_abbr, page)
		 VALUES ($1, 'undated', 'p1', 'raw cite', 1, 'U.S.', 10)`, undated)
	require.NoError(t, err)
	all = append(all, undated)

	// And one from a British treatise, which the store marks "uk"; the
	// others, from an American treatise and from a volume that is not a
	// treatise, carry no jurisdiction (issue #461).
	british := uuid.New()
	_, err = s.DB.Exec(ctx,
		`INSERT INTO moml_citations.citations_unlinked (id, moml_treatise, moml_page, raw, volume, reporter_abbr, page)
		 VALUES ($1, 'british', 'p1', 'raw cite', 1, 'U.S.', 10)`, british)
	require.NoError(t, err)
	all = append(all, british)

	// One of the citations carries the case name the detector read before it
	// (issue #387), which the stream delivers for the linker's name check
	// (issue #323); the rest have none.
	named := all[1]
	_, err = s.DB.Exec(ctx,
		`UPDATE moml_citations.citations_unlinked SET case_name = 'Smith v. Jones', case_name_source = 'direct' WHERE id = $1`, named)
	require.NoError(t, err)

	// Stream with a small batch size and collect everything delivered.
	var got []uuid.UUID
	var batchSizes []int
	err = NewMOMLCorpusStore(s.DB).StreamUnprocessedCitations(ctx, 3, func(batch []UnlinkedCitation) error {
		batchSizes = append(batchSizes, len(batch))
		for _, c := range batch {
			got = append(got, c.ID)
			if c.ID == named {
				assert.Equal(t, "Smith v. Jones", c.CaseName)
				assert.Equal(t, CaseNameDirect, c.CaseNameSource)
			} else {
				assert.Empty(t, c.CaseName, "a citation with no printed name streams an empty one")
				assert.Empty(t, c.CaseNameSource)
			}
			// The store dates each citation by its volume (moml.volumes.year)
			// before the cascade sees it; a volume with no year leaves it nil.
			switch {
			case c.ID == undated:
				assert.Nil(t, c.SourceYear, "a volume with no year gives no SourceYear")
				assert.Empty(t, c.SourceJurisdiction)
			case c.ID == british:
				assert.Equal(t, "uk", c.SourceJurisdiction, "a British treatise's citations are marked")
			default:
				if assert.NotNil(t, c.SourceYear, "SourceYear from moml.volumes") {
					assert.Equal(t, 1850, *c.SourceYear)
				}
				assert.Empty(t, c.SourceJurisdiction, "an American treatise's citations carry no jurisdiction")
			}
		}
		return nil
	})
	require.NoError(t, err)

	// Should deliver exactly the 9 unprocessed citations, none of the processed.
	want := make([]uuid.UUID, 0, 9)
	for _, id := range all {
		if !processed[id] {
			want = append(want, id)
		}
	}
	assert.Len(t, got, 9)
	for _, id := range got {
		assert.False(t, processed[id], "streamed an already-processed citation %s", id)
	}
	assert.ElementsMatch(t, want, got)

	// Batching: 9 rows at batch size 3 => batches of 3, 3, 3.
	assert.Equal(t, []int{3, 3, 3}, batchSizes)
}

// errStopStream aborts a stream from inside the callback, standing in for a
// killed job.
var errStopStream = errors.New("stop stream")

// TestStreamUnprocessedCitationsResumesIntegration covers the property the
// linker depends on for resumability: because results are committed per batch,
// a run killed partway through (a Slurm wall-time timeout) can simply be
// resubmitted, and the anti-join delivers only the citations that were never
// saved. This is what replaced the old batch-skip pre-pass, whose single giant
// transaction committed nothing when killed.
func TestStreamUnprocessedCitationsResumesIntegration(t *testing.T) {
	s := newTestStore(t)
	ctx := context.Background()

	all := make([]uuid.UUID, 10)
	for i := range all {
		all[i] = uuid.New()
		v := i
		seedUnlinked(t, s, all[i], &v)
	}

	// First run: stream, but only save the first batch before "dying".
	var saved []uuid.UUID
	err := NewMOMLCorpusStore(s.DB).StreamUnprocessedCitations(ctx, 4, func(batch []UnlinkedCitation) error {
		results := make([]*LinkResult, len(batch))
		for i := range batch {
			results[i] = &LinkResult{CitationID: batch[i].ID, Status: StatusSkippedNotWhitelisted}
			saved = append(saved, batch[i].ID)
		}
		if err := NewMOMLCorpusStore(s.DB).SaveLinkResults(ctx, results); err != nil {
			return err
		}
		return errStopStream // simulate the job being killed after one batch
	})
	require.ErrorIs(t, err, errStopStream)
	require.Len(t, saved, 4, "expected exactly one batch of 4 to be committed")

	// Second run: the resubmitted job sees only the 6 that were never saved.
	var got []uuid.UUID
	err = NewMOMLCorpusStore(s.DB).StreamUnprocessedCitations(ctx, 4, func(batch []UnlinkedCitation) error {
		for _, c := range batch {
			got = append(got, c.ID)
		}
		return nil
	})
	require.NoError(t, err)

	want := make([]uuid.UUID, 0, 6)
	for _, id := range all {
		if !slices.Contains(saved, id) {
			want = append(want, id)
		}
	}
	assert.Len(t, got, 6)
	assert.ElementsMatch(t, want, got, "resumed run must skip already-saved citations")
}

func TestSaveLinkResultsIntegration(t *testing.T) {
	s := newTestStore(t)
	ctx := context.Background()

	capID := int64(111)
	codeID := int64(999)
	erID := "er-7"
	cleaned := "5 U.S. 10"
	normalized := "5 U.S. 10"
	linked := "5 U.S. 10"
	reporter := "U.S."

	idCAP := uuid.New()
	idCode := uuid.New()
	idER := uuid.New()
	idNoMatch := uuid.New()
	idSkipped := uuid.New()

	results := []*LinkResult{
		// A CAP link: cap_case_id set, the rest of the case IDs nil.
		{CitationID: idCAP, Status: StatusLinkedCAP, MatchTier: TierCAPDirect, CAPCaseID: &capID,
			CiteCleaned: &cleaned, CiteNormalized: &normalized, CiteLinked: &linked, NameCheck: "full",
			ReporterStandard: &reporter},
		// A code-reporter link.
		{CitationID: idCode, Status: StatusLinkedCodeReporter, MatchTier: TierCodeDirect, CodeReporterID: &codeID,
			CiteCleaned: &cleaned, CiteNormalized: &normalized, CiteLinked: &linked},
		// An English Reports link (text id).
		{CitationID: idER, Status: StatusLinkedEnglishReports, MatchTier: TierERDirect, ERCaseID: &erID,
			CiteCleaned: &cleaned, CiteNormalized: &normalized, CiteLinked: &linked},
		// no_match: cite_cleaned/normalized and the tier set, everything else nil.
		{CitationID: idNoMatch, Status: StatusNoMatch, MatchTier: TierUSPageAbsent,
			CiteCleaned: &cleaned, CiteNormalized: &normalized},
		// skipped: all nullable columns nil, including an empty MatchTier that has
		// to arrive as SQL NULL. Exercises NULL encoding in every array.
		{CitationID: idSkipped, Status: StatusSkippedNotWhitelisted},
	}

	require.NoError(t, NewMOMLCorpusStore(s.DB).SaveLinkResults(ctx, results))

	// Read each row back and verify the values (and the NULLs) round-tripped.
	type row struct {
		status                          string
		tier                            *string
		capCaseID, codeReporterID       *int64
		erCaseID, cleaned, norm, linked *string
		nameCheck                       *string
		reporter                        *string
	}
	read := func(id uuid.UUID) row {
		var r row
		err := s.DB.QueryRow(ctx,
			`SELECT status, match_tier, cap_case_id, code_reporter_id, er_case_id, cite_cleaned, cite_normalized, cite_linked, name_check, reporter_standard
			 FROM moml_citations.citation_links WHERE citation_id = $1`, id).
			Scan(&r.status, &r.tier, &r.capCaseID, &r.codeReporterID, &r.erCaseID, &r.cleaned, &r.norm, &r.linked, &r.nameCheck, &r.reporter)
		require.NoError(t, err)
		return r
	}

	// name_check round-trips, and an empty one arrives as SQL NULL (issue #323).
	if nc := read(idCAP).nameCheck; assert.NotNil(t, nc) {
		assert.Equal(t, "full", *nc)
	}
	assert.Nil(t, read(idER).nameCheck)
	assert.Nil(t, read(idSkipped).nameCheck)

	// So does the reporter the citation was read as, which a citation
	// nothing read does not have (issue #530).
	if rs := read(idCAP).reporter; assert.NotNil(t, rs) {
		assert.Equal(t, "U.S.", *rs)
	}
	assert.Nil(t, read(idSkipped).reporter)

	cap := read(idCAP)
	assert.Equal(t, StatusLinkedCAP, cap.status)
	require.NotNil(t, cap.tier)
	assert.Equal(t, TierCAPDirect, *cap.tier)
	require.NotNil(t, cap.capCaseID)
	assert.Equal(t, capID, *cap.capCaseID)
	assert.Nil(t, cap.codeReporterID)
	assert.Nil(t, cap.erCaseID)
	require.NotNil(t, cap.linked)
	assert.Equal(t, linked, *cap.linked)

	code := read(idCode)
	assert.Equal(t, StatusLinkedCodeReporter, code.status)
	require.NotNil(t, code.tier)
	assert.Equal(t, TierCodeDirect, *code.tier)
	require.NotNil(t, code.codeReporterID)
	assert.Equal(t, codeID, *code.codeReporterID)
	assert.Nil(t, code.capCaseID)

	er := read(idER)
	assert.Equal(t, StatusLinkedEnglishReports, er.status)
	require.NotNil(t, er.tier)
	assert.Equal(t, TierERDirect, *er.tier)
	require.NotNil(t, er.erCaseID)
	assert.Equal(t, erID, *er.erCaseID)
	assert.Nil(t, er.capCaseID)

	nm := read(idNoMatch)
	assert.Equal(t, StatusNoMatch, nm.status)
	require.NotNil(t, nm.tier)
	assert.Equal(t, TierUSPageAbsent, *nm.tier)
	assert.Nil(t, nm.capCaseID)
	require.NotNil(t, nm.cleaned)
	assert.Equal(t, cleaned, *nm.cleaned)
	assert.Nil(t, nm.linked)

	sk := read(idSkipped)
	assert.Equal(t, StatusSkippedNotWhitelisted, sk.status)
	assert.Nil(t, sk.tier, "an empty MatchTier must be stored as NULL, not as an empty string")
	assert.Nil(t, sk.capCaseID)
	assert.Nil(t, sk.codeReporterID)
	assert.Nil(t, sk.erCaseID)
	assert.Nil(t, sk.cleaned)
	assert.Nil(t, sk.norm)
	assert.Nil(t, sk.linked)

	// ON CONFLICT DO NOTHING: re-saving the same citation_id with a different
	// status must not overwrite the existing row.
	conflicting := []*LinkResult{{CitationID: idCAP, Status: StatusNoMatch}}
	require.NoError(t, NewMOMLCorpusStore(s.DB).SaveLinkResults(ctx, conflicting))
	assert.Equal(t, StatusLinkedCAP, read(idCAP).status, "ON CONFLICT should have preserved the original row")

	// Empty input is a no-op, not an error.
	require.NoError(t, NewMOMLCorpusStore(s.DB).SaveLinkResults(ctx, nil))

	// Sanity: exactly the five rows we inserted exist.
	var n int
	require.NoError(t, s.DB.QueryRow(ctx, `SELECT count(*) FROM moml_citations.citation_links`).Scan(&n))
	assert.Equal(t, 5, n)
}

func TestLoadReporterAltAbbrsIntegration(t *testing.T) {
	s := newTestStore(t)
	ctx := context.Background()

	// Build the minimal legalhist slice the loader touches, mirroring the
	// production shape (FK to reporters + the distinct CHECK). Kept inside this
	// test rather than in newTestStore so the unrelated stream/save tests don't
	// depend on a legalhist schema. The fixture includes two real colliding
	// rows, an alternate that is itself another reporter's standard: A.D. is
	// Am. Dec.'s only alternate, and S.C. is one of S. Ct.'s three.
	reporters := []string{"Serg. & Rawl.", "U.S.", "Mass.", "Am. Dec.", "A.D.", "S. Ct.", "S.C."}
	setup := []string{
		`DROP SCHEMA IF EXISTS legalhist CASCADE`,
		`CREATE SCHEMA legalhist`,
		`CREATE TABLE legalhist.reporters (reporter_standard text PRIMARY KEY)`,
		`CREATE TABLE legalhist.reporters_abbreviations (
			reporter_standard text NOT NULL REFERENCES legalhist.reporters(reporter_standard),
			alt_abbr text NOT NULL,
			CONSTRAINT reporters_abbreviations_distinct_check CHECK (reporter_standard <> alt_abbr)
		)`,
		`INSERT INTO legalhist.reporters (reporter_standard) VALUES
			('Serg. & Rawl.'), ('U.S.'), ('Mass.'), ('Am. Dec.'), ('A.D.'), ('S. Ct.'), ('S.C.')`,
		`INSERT INTO legalhist.reporters_abbreviations (reporter_standard, alt_abbr) VALUES
			('Serg. & Rawl.', 'Serg. & Rawle'),
			('U.S.', 'US'),
			('U.S.', 'U. S.'),
			('Am. Dec.', 'A.D.'),
			('S. Ct.', 'S.C.'),
			('S. Ct.', 'Sup.Ct.'),
			('S. Ct.', 'Sup.Ct.Rep.')`,
		// 'Mass.' deliberately has no alt rows: it must be absent from the map.
	}
	for _, stmt := range setup {
		_, err := s.DB.Exec(ctx, stmt)
		require.NoError(t, err, "setup: %s", stmt)
	}

	got, err := s.LoadReporterAltAbbrs(ctx)
	require.NoError(t, err)

	// Exact order, not ElementsMatch: the loader's ORDER BY … COLLATE "C" makes
	// the probe order deterministic, byte-ordered ("U. S." before "US").
	assert.Equal(t, []string{"U. S.", "US"}, got["U.S."])
	assert.Equal(t, []string{"Serg. & Rawle"}, got["Serg. & Rawl."])
	_, hasMass := got["Mass."]
	assert.False(t, hasMass, "a reporter with no alt rows should be absent from the map")

	// A standard spelling trumps an alternative one (issue #289): an alternate
	// that is another reporter's reporter_standard is not loaded. "S.C." sorts
	// first under COLLATE "C" ('.' < 'u'), so its exclusion must not disturb
	// the order of what remains.
	assert.Equal(t, []string{"Sup.Ct.", "Sup.Ct.Rep."}, got["S. Ct."])
	_, hasAmDec := got["Am. Dec."]
	assert.False(t, hasAmDec, "a reporter whose only alternate is another reporter's standard is absent, like one with no alternates")
	assert.Len(t, got, 3)
	for std, alts := range got {
		for _, alt := range alts {
			assert.NotContains(t, reporters, alt, "alternate %q of %q is a reporter_standard", alt, std)
		}
	}
}

// TestGetReporterWhitelistFallbackIntegration checks that a whitelist row's
// fallback_standard arrives as a Fallback entry describing the fallback
// reporter, not the spelling's own (issue #358), and that fallback_any_miss and
// paged_volumes arrive on the entries they belong to (issue #331).
func TestGetReporterWhitelistFallbackIntegration(t *testing.T) {
	s := newTestStore(t)
	ctx := context.Background()

	setup := []string{
		`DROP SCHEMA IF EXISTS legalhist CASCADE`,
		`CREATE SCHEMA legalhist`,
		`CREATE TABLE legalhist.reporters (
			reporter_standard text PRIMARY KEY, jurisdiction text, single_vol boolean,
			type text, reporter_cap text, cited_by_year_from integer, paged_volumes integer,
			year_start integer
		)`,
		`CREATE TABLE legalhist.reporters_diffvols (reporter_standard text NOT NULL, vol integer, cap_vol integer, cap_reporter text)`,
		`CREATE TABLE legalhist.whitelist (
			reporter_found text PRIMARY KEY,
			reporter_standard text REFERENCES legalhist.reporters(reporter_standard),
			junk boolean NOT NULL,
			fallback_standard text REFERENCES legalhist.reporters(reporter_standard),
			fallback_any_miss boolean NOT NULL DEFAULT false
		)`,
		`INSERT INTO legalhist.reporters (reporter_standard, jurisdiction, reporter_cap) VALUES
			('Den', 'uk:cr', NULL), ('Denio', 'us:ny', NULL), ('Howard', 'us:ms', NULL), ('How.', 'us:us', NULL),
			('N.J.L.', 'us:nj', NULL), ('N.J. Eq.', 'us:nj', NULL)`,
		`INSERT INTO legalhist.reporters (reporter_standard, jurisdiction, single_vol, paged_volumes) VALUES
			('Dick', 'uk:ch', true, 2)`,
		`UPDATE legalhist.reporters SET year_start = 1844 WHERE reporter_standard = 'Den'`,
		`UPDATE legalhist.reporters SET year_start = 1845 WHERE reporter_standard = 'Denio'`,
		`INSERT INTO legalhist.reporters_diffvols VALUES ('How.', 1, 42, 'U.S.')`,
		`INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk, fallback_standard) VALUES
			('Den.', 'Den', false, 'Denio'),
			('Howard', 'Howard', false, 'How.'),
			('Denio', 'Denio', false, NULL),
			('Dick.', 'Dick', false, 'Denio')`,
		`INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk, fallback_standard, fallback_any_miss) VALUES
			('N. J.', 'N.J.L.', false, 'N.J. Eq.', true)`,
		// What a spelling means in the opinions of one state (issue #522).
		`INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk) VALUES ('How.', 'How.', false), ('id.', NULL, true)`,
		`CREATE TABLE legalhist.whitelist_state_readings (
			reporter_found text NOT NULL REFERENCES legalhist.whitelist(reporter_found),
			jurisdiction text NOT NULL,
			reporter_standard text NOT NULL REFERENCES legalhist.reporters(reporter_standard),
			PRIMARY KEY (reporter_found, jurisdiction)
		)`,
		`INSERT INTO legalhist.whitelist_state_readings VALUES
			('How.', 'us:ms', 'Howard'), ('How.', 'us:ny', 'Denio'), ('id.', 'us:ny', 'Denio')`,
	}
	for _, stmt := range setup {
		_, err := s.DB.Exec(ctx, stmt)
		require.NoError(t, err, "setup: %s", stmt)
	}

	got, err := s.GetReporterWhitelist(ctx)
	require.NoError(t, err)

	den := got["Den."]
	require.NotNil(t, den)
	assert.True(t, den.UK, "the spelling's own reporter is English")
	require.NotNil(t, den.Fallback)
	assert.Equal(t, "Denio", *den.Fallback.ReporterStandard)
	assert.False(t, den.Fallback.UK, "the fallback describes its own reporter")

	howard := got["Howard"]
	require.NotNil(t, howard)
	assert.False(t, howard.CAPDifferent)
	require.NotNil(t, howard.Fallback)
	assert.True(t, howard.Fallback.CAPDifferent, "the fallback's diffvols are its own")

	assert.Nil(t, got["Denio"].Fallback, "a row without a fallback has none")

	nj := got["N. J."]
	require.NotNil(t, nj)
	assert.True(t, nj.FallbackAnyMiss)
	assert.False(t, den.FallbackAnyMiss, "fallback_any_miss defaults to false")

	dick := got["Dick."]
	require.NotNil(t, dick)
	assert.Equal(t, 2, dick.PagedVolumes)
	assert.Equal(t, 0, dick.Fallback.PagedVolumes, "the fallback's paged_volumes are its own")
	assert.Equal(t, 0, den.PagedVolumes, "a NULL paged_volumes loads as 0")

	// The first year of each reading's reporter (issue #461); a NULL loads
	// as 0, which is no year.
	assert.Equal(t, 1844, den.YearStart)
	assert.Equal(t, 1845, den.Fallback.YearStart, "the fallback's year is its own")
	assert.Equal(t, 0, howard.YearStart)

	// A state reading describes the state's reporter, not the spelling's own
	// (issue #522); a row without one has a nil map, and a reading of a junk
	// spelling is left out.
	how := got["How."]
	require.NotNil(t, how)
	assert.True(t, how.CAPDifferent)
	require.Len(t, how.StateReadings, 2)
	assert.Equal(t, "Howard", *how.StateReadings["us:ms"].ReporterStandard)
	assert.Equal(t, "us:ms", how.StateReadings["us:ms"].Jurisdiction)
	assert.False(t, how.StateReadings["us:ms"].CAPDifferent, "the state reading's diffvols are its own")
	assert.Equal(t, 1845, how.StateReadings["us:ny"].YearStart)
	assert.Nil(t, how.StateReadings["us:ny"].StateReadings)
	assert.Nil(t, den.StateReadings)
	assert.Nil(t, got["id."].StateReadings)
}

func TestLoadCAPCitationsIntegration(t *testing.T) {
	s := newTestStore(t)
	ctx := context.Background()

	// Minimal cap slice: just the citations table the loader reads.
	setup := []string{
		`DROP SCHEMA IF EXISTS cap CASCADE`,
		`CREATE SCHEMA cap`,
		`CREATE TABLE cap.citations (cite text NOT NULL, type text NOT NULL, "case" bigint NOT NULL)`,
		`INSERT INTO cap.citations (cite, type, "case") VALUES
			('5 U.S. 10', 'official', 111),
			('108 S. Ct. 185', 'official', 222),
			('108 S. Ct. 185', 'official', 333),
			('2 Mass. 4', 'official', 444),
			('2 Mass. 4', 'parallel', 444),
			('61 Kan. 859', 'official', 555),
			('61 Kan. 859', 'official', 666),
			('61 Kan. 859', 'official', 777)`,
		// The page counts the shared loader ranks by. 333 is the one-page
		// memorandum beside 222; 555 has no range, 666 an inverted one, and 777
		// has no cap.cases row at all, so all three count as 0 pages.
		`CREATE TABLE cap.cases (id bigint PRIMARY KEY, first_page integer, last_page integer)`,
		`INSERT INTO cap.cases VALUES (111, 10, 12), (222, 185, 190), (333, 185, 185), (444, 4, 9),
			(555, NULL, NULL), (666, 870, 859)`,
	}
	for _, stmt := range setup {
		_, err := s.DB.Exec(ctx, stmt)
		require.NoError(t, err, "setup: %s", stmt)
	}

	got, err := s.LoadCAPCitations(ctx)
	require.NoError(t, err)

	// An unambiguous cite is kept; a cite belonging to two cases is dropped; a
	// cite appearing twice for the SAME case is one distinct case, so it stays.
	assert.Equal(t, map[string]int64{
		"5 U.S. 10": 111,
		"2 Mass. 4": 444,
	}, got)

	// The shared loader holds exactly what that drops, each cite with its
	// distinct cases and their page counts, longest first and then by ID; a
	// case with no usable range, or no cap.cases row, counts as 0 pages
	// (issue #359).
	shared, err := s.LoadCAPSharedCitations(ctx)
	require.NoError(t, err)
	assert.Equal(t, map[string][]SharedCase{
		"108 S. Ct. 185": {{ID: 222, Pages: 6}, {ID: 333, Pages: 1}},
		"61 Kan. 859":    {{ID: 555, Pages: 0}, {ID: 666, Pages: 0}, {ID: 777, Pages: 0}},
	}, shared)
}

func TestLoadCodeReporterCitationsIntegration(t *testing.T) {
	s := newTestStore(t)
	ctx := context.Background()

	// Minimal code_reporter slice: only the columns the loader reads.
	setup := []string{
		`DROP SCHEMA IF EXISTS legalhist CASCADE`,
		`CREATE SCHEMA legalhist`,
		`CREATE TABLE legalhist.code_reporter (
			id bigint PRIMARY KEY,
			official_citation text NOT NULL,
			parallel_citation text
		)`,
		`INSERT INTO legalhist.code_reporter (id, official_citation, parallel_citation) VALUES
			(1, '1 Code Rep. 5', NULL),
			(2, '1 Code Rep. 59', NULL),
			(3, '1 Code Rep. 59', NULL),
			(4, '2 Code Rep. 153', '4 Sandf. 21; 6 N.Y. Super. Ct. 21'),
			(5, '3 Code Rep. 67', '1 Code Rep. 91 (1848)'),
			(6, '3 Code Rep. 103', '21 F. Cas 863; Cox, Manual Trade-Mark Cas. 51'),
			(7, '2 Code Rep. 7', '1 Code Rep. 5'),
			(8, '3 Code Rep. 39', '3 Code Rep. 39')`,
	}
	for _, stmt := range setup {
		_, err := s.DB.Exec(ctx, stmt)
		require.NoError(t, err, "setup: %s", stmt)
	}

	got, err := s.LoadCodeReporterCitations(ctx)
	require.NoError(t, err)

	assert.Equal(t, map[string]int64{
		// Officials shared by two rows (ids 2 and 3) are dropped; '1 Code Rep. 5'
		// is dropped because id 7's parallel collides with id 1's official.
		"2 Code Rep. 153": 4,
		"3 Code Rep. 67":  5,
		"3 Code Rep. 103": 6,
		"2 Code Rep. 7":   7,
		// A parallel equal to its own official is one distinct id: kept once.
		"3 Code Rep. 39": 8,
		// "; "-separated parallels split into individual keys.
		"4 Sandf. 21":          4,
		"6 N.Y. Super. Ct. 21": 4,
		// A trailing parenthetical year is stripped.
		"1 Code Rep. 91": 5,
		// Comma-joined segments are NOT split (reporter names contain commas);
		// they stay as literal keys no probe string will match.
		"21 F. Cas 863":                  6,
		"Cox, Manual Trade-Mark Cas. 51": 6,
	}, got)
}

func TestLoadEnglishReportsCitationsIntegration(t *testing.T) {
	s := newTestStore(t)
	ctx := context.Background()

	// Minimal english_reports slice: only the columns the loader reads.
	setup := []string{
		`DROP SCHEMA IF EXISTS english_reports CASCADE`,
		`CREATE SCHEMA english_reports`,
		`CREATE TABLE english_reports.cases (
			id text PRIMARY KEY,
			er_cite text NOT NULL,
			er_parallel_cite text
		)`,
		`INSERT INTO english_reports.cases (id, er_cite, er_parallel_cite) VALUES
			('c1', '24 E.R. 1053', '3 P Wms 258'),
			('c2', '84 E.R. 256', '2 Keb 408'),
			('c3', '84 E.R. 256', '2 Keb 409'),
			('c4', '57 E.R. 1001', '3 Sim 273'),
			('c5', '57 E.R. 1002', '3 Sim 273'),
			('c6', '57 E.R. 1003', '3 Sim 273'),
			('c7', '99 E.R. 944', NULL)`,
	}
	for _, stmt := range setup {
		_, err := s.DB.Exec(ctx, stmt)
		require.NoError(t, err, "setup: %s", stmt)
	}

	got, err := s.LoadEnglishReportsCitations(ctx)
	require.NoError(t, err)

	// Ambiguous cites are KEPT and flagged rather than dropped, which is where
	// this diverges from LoadCAPCitations: the linker needs the key present to
	// report uk_page_ambiguous instead of uk_page_absent (#256). They carry the
	// cases that share them, in order of id, so that a printed case name can
	// choose one (#323).
	assert.Equal(t, map[string]ERCase{
		// Unambiguous under both the reprint cite and the nominate cite.
		"24 E.R. 1053": {ID: "c1", Cases: 1},
		"3 P Wms 258":  {ID: "c1", Cases: 1},
		// One reprint page carrying two decisions: no case, flagged.
		"84 E.R. 256": {Ambiguous: true, Cases: 2, IDs: []string{"c2", "c3"}},
		// ...whose nominate cites are themselves distinct and still resolve.
		"2 Keb 408": {ID: "c2", Cases: 1},
		"2 Keb 409": {ID: "c3", Cases: 1},
		// A nominate cite shared by three cases, each with its own reprint page.
		"3 Sim 273":    {Ambiguous: true, Cases: 3, IDs: []string{"c4", "c5", "c6"}},
		"57 E.R. 1001": {ID: "c4", Cases: 1},
		"57 E.R. 1002": {ID: "c5", Cases: 1},
		"57 E.R. 1003": {ID: "c6", Cases: 1},
		// A NULL parallel cite contributes only its reprint cite.
		"99 E.R. 944": {ID: "c7", Cases: 1},
	}, got)
}

func TestLoadNamedStubCasesIntegration(t *testing.T) {
	s := newTestStore(t)
	ctx := context.Background()

	// The loader reads only the key of the metadata table.
	for _, stmt := range []string{
		`CREATE SCHEMA IF NOT EXISTS legalhist`,
		`DROP TABLE IF EXISTS legalhist.stub_case_metadata`,
		`CREATE TABLE legalhist.stub_case_metadata (cite text PRIMARY KEY, party_names text)`,
		`INSERT INTO legalhist.stub_case_metadata VALUES ('14 East 291', 'Denison v. Richardson')`,
	} {
		_, err := s.DB.Exec(ctx, stmt)
		require.NoError(t, err, "setup: %s", stmt)
	}

	got, err := s.LoadNamedStubCases(ctx)
	require.NoError(t, err)
	assert.Equal(t, map[string]struct{}{"14 East 291": {}}, got)
}

// TestLoadYearsIntegration covers the four year loaders behind the
// anachronism test (issue #319): rows with no year are left out, so the linker
// reads a missing key as an unknown year, and the English Reports fall back to
// er_year where Murrell gives none.
func TestLoadYearsIntegration(t *testing.T) {
	s := newTestStore(t)
	ctx := context.Background()

	// Minimal slices of the four tables: only the columns the loaders read.
	setup := []string{
		`DROP SCHEMA IF EXISTS cap CASCADE`,
		`CREATE SCHEMA cap`,
		`CREATE TABLE cap.cases (id bigint PRIMARY KEY, decision_year integer)`,
		`INSERT INTO cap.cases VALUES (111, 1851), (222, NULL)`,
		`CREATE SCHEMA IF NOT EXISTS legalhist`,
		`DROP TABLE IF EXISTS legalhist.code_reporter`,
		`CREATE TABLE legalhist.code_reporter (id bigint PRIMARY KEY, decision_year integer NOT NULL)`,
		`INSERT INTO legalhist.code_reporter VALUES (1, 1848)`,
		`DROP SCHEMA IF EXISTS english_reports CASCADE`,
		`CREATE SCHEMA english_reports`,
		`CREATE TABLE english_reports.cases (id text PRIMARY KEY, er_year integer NOT NULL, murrell_year integer)`,
		`INSERT INTO english_reports.cases VALUES ('er-m', 1790, 1788), ('er-y', 1790, NULL)`,
	}
	for _, stmt := range setup {
		_, err := s.DB.Exec(ctx, stmt)
		require.NoError(t, err, "setup: %s", stmt)
	}

	capYears, err := s.LoadCAPCaseYears(ctx)
	require.NoError(t, err)
	assert.Equal(t, map[int64]int{111: 1851}, capYears)

	codeYears, err := s.LoadCodeReporterYears(ctx)
	require.NoError(t, err)
	assert.Equal(t, map[int64]int{1: 1848}, codeYears)

	erYears, err := s.LoadERCaseYears(ctx)
	require.NoError(t, err)
	assert.Equal(t, map[string]int{
		"er-m": 1788, // murrell_year wins over er_year
		"er-y": 1790, // er_year stands in where Murrell gives none
	}, erYears)
}

// TestSaveLinkResultsStubIntegration covers the tenth column: a stub link
// records its key in stub_cite, and every other kind of result leaves it NULL.
func TestSaveLinkResultsStubIntegration(t *testing.T) {
	s := newTestStore(t)
	ctx := context.Background()

	stub := "34 L.T. 100"
	cleaned := "34 L.T. 100"
	idStub := uuid.New()
	idNoMatch := uuid.New()
	seedUnlinked(t, s, idStub, nil)
	seedUnlinked(t, s, idNoMatch, nil)

	results := []*LinkResult{
		{CitationID: idStub, Status: StatusLinkedStub, MatchTier: TierStubDirect,
			StubCite: &stub, CiteCleaned: &cleaned, CiteNormalized: &cleaned, CiteLinked: &stub},
		{CitationID: idNoMatch, Status: StatusNoMatch, MatchTier: TierUKReporterAbsent,
			CiteCleaned: &cleaned, CiteNormalized: &cleaned},
	}
	require.NoError(t, NewMOMLCorpusStore(s.DB).SaveLinkResults(ctx, results))

	var status, tier string
	var stubCite, linked *string
	err := s.DB.QueryRow(ctx,
		`SELECT status, match_tier, stub_cite, cite_linked FROM moml_citations.citation_links WHERE citation_id = $1`, idStub).
		Scan(&status, &tier, &stubCite, &linked)
	require.NoError(t, err)
	assert.Equal(t, StatusLinkedStub, status)
	assert.Equal(t, TierStubDirect, tier)
	if assert.NotNil(t, stubCite) {
		assert.Equal(t, stub, *stubCite)
	}
	if assert.NotNil(t, linked) {
		assert.Equal(t, stub, *linked)
	}

	err = s.DB.QueryRow(ctx,
		`SELECT status, match_tier, stub_cite, cite_linked FROM moml_citations.citation_links WHERE citation_id = $1`, idNoMatch).
		Scan(&status, &tier, &stubCite, &linked)
	require.NoError(t, err)
	assert.Equal(t, StatusNoMatch, status)
	assert.Equal(t, TierUKReporterAbsent, tier)
	assert.Nil(t, stubCite)
	assert.Nil(t, linked)
}

// TestSaveLinkResultsRegistersStubsIntegration covers issue #533: the stubs
// the linker made for a batch are in legalhist.stub_cases once the batch is
// saved, each once, whichever corpus's ledger saved it, and a stub that is
// there already is left as it was.
func TestSaveLinkResultsRegistersStubsIntegration(t *testing.T) {
	s := newTestStore(t)
	ctx := context.Background()

	// The registry as the migrations make it, without the foreign key onto
	// legalhist.reporters.
	for _, stmt := range []string{
		`CREATE SCHEMA IF NOT EXISTS legalhist`,
		`DROP TABLE IF EXISTS legalhist.stub_cases CASCADE`,
		`CREATE TABLE legalhist.stub_cases (
			cite text PRIMARY KEY,
			reporter_standard text NOT NULL,
			volume integer,
			page integer NOT NULL CHECK (page > 0),
			created_at timestamp with time zone DEFAULT now() NOT NULL,
			vol_year integer,
			CONSTRAINT stub_cases_volume_or_vol_year_check CHECK ((volume IS NOT NULL AND volume > 0) OR vol_year IS NOT NULL),
			CONSTRAINT stub_cases_reporter_vol_year_volume_page_uq UNIQUE NULLS NOT DISTINCT (reporter_standard, vol_year, volume, page)
		)`,
		// One stub is registered already, long ago.
		`INSERT INTO legalhist.stub_cases (cite, reporter_standard, volume, page, created_at)
		 VALUES ('34 L.T. 100', 'L.T.', 34, 100, '2026-09-08')`,
	} {
		_, err := s.DB.Exec(ctx, stmt)
		require.NoError(t, err, "setup: %s", stmt)
	}

	vol, year := 34, 1905
	old := &StubCase{Cite: "34 L.T. 100", ReporterStandard: "L.T.", Volume: &vol, Page: 100}
	fresh := &StubCase{Cite: "34 L.T. 200", ReporterStandard: "L.T.", Volume: &vol, Page: 200}
	byYear := &StubCase{Cite: "[1905] K.B. 22", ReporterStandard: "K.B.", VolYear: &year, Page: 22}
	named := "14 East 291" // a stub someone identified: linked to, with nothing to register

	var results []*LinkResult
	link := func(stub *StubCase, cite string) {
		id := uuid.New()
		seedUnlinked(t, s, id, nil)
		results = append(results, &LinkResult{CitationID: id, Status: StatusLinkedStub, MatchTier: TierStubDirect,
			StubCite: &cite, CiteLinked: &cite, Stub: stub})
	}
	link(old, old.Cite)
	link(fresh, fresh.Cite)
	link(fresh, fresh.Cite) // cited twice in the batch
	link(byYear, byYear.Cite)
	link(nil, named)
	require.NoError(t, NewMOMLCorpusStore(s.DB).SaveLinkResults(ctx, results))

	type row struct {
		Cite, Reporter  string
		VolYear, Volume *int
		Page            int
		Old             bool
	}
	read := func() []row {
		rows, err := s.DB.Query(ctx, `
			SELECT cite, reporter_standard, vol_year, volume, page, created_at < '2026-10-01'
			FROM legalhist.stub_cases ORDER BY cite COLLATE "C"`)
		require.NoError(t, err)
		defer rows.Close()
		var got []row
		for rows.Next() {
			var r row
			require.NoError(t, rows.Scan(&r.Cite, &r.Reporter, &r.VolYear, &r.Volume, &r.Page, &r.Old))
			got = append(got, r)
		}
		require.NoError(t, rows.Err())
		return got
	}
	want := []row{
		{Cite: "34 L.T. 100", Reporter: "L.T.", Volume: &vol, Page: 100, Old: true},
		{Cite: "34 L.T. 200", Reporter: "L.T.", Volume: &vol, Page: 200},
		{Cite: "[1905] K.B. 22", Reporter: "K.B.", VolYear: &year, Page: 22},
	}
	assert.Equal(t, want, read())

	var links int
	require.NoError(t, s.DB.QueryRow(ctx,
		`SELECT count(*) FROM moml_citations.citation_links WHERE status = 'linked_stub'`).Scan(&links))
	assert.Equal(t, 5, links, "every link is saved, to a stub made or to one already there")

	// A link to a stub the linker made records it as the candidate too, which
	// is what make db-stubs counts; a link to an identified stub has none.
	var candidates, wrong int
	require.NoError(t, s.DB.QueryRow(ctx, `
		SELECT count(stub_candidate), count(*) FILTER (WHERE stub_candidate IS DISTINCT FROM stub_cite AND stub_cite <> '14 East 291')
		FROM moml_citations.citation_links`).Scan(&candidates, &wrong))
	assert.Equal(t, 4, candidates)
	assert.Zero(t, wrong)

	// The other corpus's ledger registers in the same table, and a stub the
	// first corpus made is not made again.
	_, err := s.DB.Exec(ctx, `CREATE SCHEMA IF NOT EXISTS opinion_citations`)
	require.NoError(t, err)
	_, err = s.DB.Exec(ctx, `CREATE TABLE IF NOT EXISTS opinion_citations.citation_links (LIKE moml_citations.citation_links INCLUDING ALL)`)
	require.NoError(t, err)
	_, err = s.DB.Exec(ctx, `TRUNCATE opinion_citations.citation_links`)
	require.NoError(t, err)
	other := &StubCase{Cite: "35 L.T. 1", ReporterStandard: "L.T.", Volume: ptr(35), Page: 1}
	capResults := []*LinkResult{
		{CitationID: uuid.New(), Status: StatusLinkedStub, MatchTier: TierStubDirect, StubCite: &fresh.Cite, Stub: fresh},
		{CitationID: uuid.New(), Status: StatusLinkedStub, MatchTier: TierStubDirect, StubCite: &other.Cite, Stub: other},
	}
	require.NoError(t, NewOpinionCorpusStore(s.DB).SaveLinkResults(ctx, capResults))
	want = []row{want[0], want[1], {Cite: "35 L.T. 1", Reporter: "L.T.", Volume: ptr(35), Page: 1}, want[2]}
	assert.Equal(t, want, read())
}

// TestLoadCaseNamesIntegration covers the two loaders of the names the linker
// compares with the case name printed before a citation (issue #323).
func TestLoadCaseNamesIntegration(t *testing.T) {
	s := newTestStore(t)
	ctx := context.Background()

	setup := []string{
		`DROP SCHEMA IF EXISTS cap CASCADE`,
		`CREATE SCHEMA cap`,
		`CREATE TABLE cap.cases (id bigint PRIMARY KEY, name_abbreviation text NOT NULL, first_page integer, last_page integer)`,
		`INSERT INTO cap.cases VALUES (1, 'Smith v. Jones', 100, 112), (2, 'In re Kahley', 113, 113), (3, '', NULL, NULL),
			(4, 'Doe v. Roe', 20, 10)`,
		`DROP SCHEMA IF EXISTS english_reports CASCADE`,
		`CREATE SCHEMA english_reports`,
		`CREATE TABLE english_reports.cases (id text PRIMARY KEY, er_name text, murrell_title text)`,
		`INSERT INTO english_reports.cases VALUES
			('c1', 'Wetherell against Clerkson', 'Wetherell v Clerkson'),
			('c2', 'Medina vers Stoughton', NULL),
			('c3', NULL, 'Bailey v Harris'),
			('c4', NULL, NULL),
			('c5', '', '')`,
	}
	for _, stmt := range setup {
		_, err := s.DB.Exec(ctx, stmt)
		require.NoError(t, err, "setup: %s", stmt)
	}

	capNames, err := s.LoadCAPCaseNames(ctx)
	require.NoError(t, err)
	// A case with an empty name is left out: there is nothing to compare.
	assert.Equal(t, map[int64]string{1: "Smith v. Jones", 2: "In re Kahley", 4: "Doe v. Roe"}, capNames)

	// The pages after a case's first (issue #522). A case of one page, with
	// no page numbers, or whose last page is before its first is left out.
	capPages, err := s.LoadCAPCasePages(ctx)
	require.NoError(t, err)
	assert.Equal(t, map[int64]int32{1: 12}, capPages)

	erNames, err := s.LoadERCaseNames(ctx)
	require.NoError(t, err)
	// Either name may be missing; a case with neither is left out.
	assert.Equal(t, map[string]ERNames{
		"c1": {Name: "Wetherell against Clerkson", Title: "Wetherell v Clerkson"},
		"c2": {Name: "Medina vers Stoughton"},
		"c3": {Title: "Bailey v Harris"},
	}, erNames)
}

func TestLoadReporterTitlesIntegration(t *testing.T) {
	s := newTestStore(t)
	ctx := context.Background()

	setup := []string{
		`DROP SCHEMA IF EXISTS legalhist CASCADE`,
		`CREATE SCHEMA legalhist`,
		`CREATE TABLE legalhist.reporters (reporter_standard text PRIMARY KEY, reporter_title text, type text)`,
		`INSERT INTO legalhist.reporters VALUES
			('Car & P', 'Carrington & Payne''s Nisi Prius Reports', 'nominate'),
			('Kan.', 'Kansas Reports', NULL),
			('Untitled', NULL, 'nominate'),
			('Stat. Vict.', 'Regnal-year statute citations, reign of Victoria', 'statute')`,
	}
	for _, stmt := range setup {
		_, err := s.DB.Exec(ctx, stmt)
		require.NoError(t, err, "setup: %s", stmt)
	}

	titles, err := s.LoadReporterTitles(ctx)
	require.NoError(t, err)
	// A reporter with no title has nothing to abbreviate, and a statute row
	// is not a reporter of cases.
	assert.Equal(t, map[string]string{
		"Car & P": "Carrington & Payne's Nisi Prius Reports",
		"Kan.":    "Kansas Reports",
	}, titles)
}
