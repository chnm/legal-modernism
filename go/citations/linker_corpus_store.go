package citations

import (
	"context"
	"errors"
	"fmt"
	"log/slog"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// ErrNoCorpus is returned by a CorpusStore built as a bare literal rather than
// by NewMOMLCorpusStore or NewOpinionCorpusStore: such a store knows no tables,
// and without this it would stream nothing and report success.
var ErrNoCorpus = errors.New("citations: corpus store built without a corpus; use NewMOMLCorpusStore or NewOpinionCorpusStore")

// CorpusStore is one corpus's citation ledger: the citations_unlinked table
// its detector fills and the citation_links table its linker writes. The MOML
// treatises and the CAP opinions each have one (issue #74), with the same
// columns apart from the citing key, so the two stores differ only in their
// SQL. Everything a linker reads that is not about one corpus -- the whitelist,
// the CAP, FreeLaw, code reporter and English Reports cite strings, the page
// spans, the identified stubs and the years -- stays on LinkerDBStore. The one
// table a ledger writes that is not its own is legalhist.stub_cases, the
// registry both corpora's stub links point at (SaveLinkResults).
type CorpusStore struct {
	DB     *pgxpool.Pool
	stream string // the anti-join that delivers the unprocessed citations
	insert string // the INSERT ... unnest that saves a batch of results
	// scan reads one streamed row into a citation, including its SourceYear.
	// Each corpus keys the citing document differently (a psmid, a case id),
	// so the row's shape and where the year comes from are the store's to
	// know; the cascade sees only the year.
	scan func(rows pgx.Rows, c *UnlinkedCitation) error
	// prepare is what Prepare runs once before the stream: loading what scan
	// needs, or checking that the ledger's tables exist. May be nil.
	prepare  func(ctx context.Context) error
	prepared bool
}

// Prepare readies the store for a run: the MOML store loads the volume years
// its scan dates citations by, and logs how many. A driver calls it after the
// lookup tables load and before linking starts, so that whatever the ledger
// needs is loaded and logged with the other tables and a failure is a startup
// failure rather than a stream failure minutes in. StreamUnprocessedCitations
// calls it itself if no one has, so a store is never streamed unprepared. A
// store is for one run, on one goroutine at a time.
func (s *CorpusStore) Prepare(ctx context.Context) error {
	if s.stream == "" || s.scan == nil {
		return ErrNoCorpus
	}
	if s.prepared {
		return nil
	}
	if s.prepare != nil {
		if err := s.prepare(ctx); err != nil {
			return err
		}
	}
	s.prepared = true
	return nil
}

// NewMOMLCorpusStore returns the store over moml_citations: the citations
// cite-detector-moml finds on the pages of the treatises, and cite-linker's
// results.
//
// The citing document's year comes from moml.volumes.year by psmid, the
// volume the page belongs to, looked up at scan time in a map the store loads
// before it streams (about 25K volumes). Looking it up here rather than joining
// moml.volumes into the stream keeps the anti-join's SQL, and so its plan,
// exactly what it was; a volume with no year, or none in the table, leaves
// SourceYear nil, which is what left the psmid out of the map before.
func NewMOMLCorpusStore(db *pgxpool.Pool) *CorpusStore {
	var years map[string]int
	// The volumes of the British treatises, for choosing between a spelling's
	// two readings (issue #461): their citations carry the jurisdiction "uk".
	// Only they do. A British book seldom cites an American report, so in one
	// a spelling that could be either is the British reporter; an American
	// book cites the English reports constantly, so its country says nothing
	// about which is meant, and its citations carry no jurisdiction.
	var british map[string]bool
	s := &CorpusStore{
		DB: db,
		stream: `
		SELECT cu.id, cu.moml_treatise, cu.raw, cu.volume, cu.reporter_abbr, cu.page, cu.year,
		       COALESCE(cu.case_name, ''), COALESCE(cu.case_name_source, '')
		FROM moml_citations.citations_unlinked cu
		WHERE NOT EXISTS (
			SELECT 1 FROM moml_citations.citation_links cl WHERE cl.citation_id = cu.id
		)
		`,
		insert: linksInsertSQL("moml_citations.citation_links"),
	}
	s.prepare = func(ctx context.Context) error {
		slog.Info("loading treatise years")
		var err error
		years, err = loadYears[string](ctx, db, "treatise years",
			`SELECT psmid, year FROM moml.volumes WHERE year IS NOT NULL`, 25_000)
		if err != nil {
			return err
		}
		// The count is the one number that shows the anachronism gate has its
		// input: with no years loaded no MOML link is ever refused.
		if len(years) == 0 {
			slog.Warn("no treatise years loaded; no link will be refused as anachronistic (issue #319)")
		}
		slog.Info("loaded treatise years", "treatises", len(years))

		british = make(map[string]bool, 12_000)
		rows, err := db.Query(ctx, `
			SELECT v.psmid
			FROM moml.volumes v
			JOIN moml.editions e ON e.bibliographicid = v.bibliographicid
			JOIN moml.treatises t ON t.bibliographicid = COALESCE(e.copy_of, e.bibliographicid)
			WHERE t.jurisdiction = 'UK'`)
		if err != nil {
			return fmt.Errorf("loading British treatise volumes: %w", err)
		}
		defer rows.Close()
		for rows.Next() {
			var psmid string
			if err := rows.Scan(&psmid); err != nil {
				return fmt.Errorf("scanning British treatise volume: %w", err)
			}
			british[psmid] = true
		}
		if err := rows.Err(); err != nil {
			return fmt.Errorf("iterating British treatise volumes: %w", err)
		}
		slog.Info("loaded British treatise volumes", "volumes", len(british))
		return nil
	}
	s.scan = func(rows pgx.Rows, c *UnlinkedCitation) error {
		var psmid string
		if err := rows.Scan(&c.ID, &psmid, &c.Raw, &c.Volume, &c.ReporterAbbr, &c.Page, &c.Year, &c.CaseName, &c.CaseNameSource); err != nil {
			return err
		}
		if y, ok := years[psmid]; ok {
			c.SourceYear = &y
		}
		if british[psmid] {
			c.SourceJurisdiction = "uk"
		}
		return nil
	}
	return s
}

// NewOpinionCorpusStore returns the store over opinion_citations: the
// citations cite-detector-cap finds in the text of CAP opinions, and
// cite-linker-cap's results (issue #74). The citing document is the case the
// opinion belongs to, so its year is cap.cases.decision_year, joined into the
// stream; a citation whose case has no year, or no row, streams with a nil
// SourceYear and is never refused as anachronistic. A case is of the same
// year as itself, so an opinion's citation of its own case links. The case's
// state, as legalhist.cap_jurisdiction_codes spells it, is joined in the same
// way as SourceJurisdiction (issue #401).
//
// Its Prepare has nothing to load; it checks that the ledger's tables exist,
// which they do not until the migration that creates them is applied, so that
// a run against a database still waiting for make db-up fails at startup
// rather than after the lookup tables have loaded.
func NewOpinionCorpusStore(db *pgxpool.Pool) *CorpusStore {
	return &CorpusStore{
		DB: db,
		prepare: func(ctx context.Context) error {
			for _, table := range []string{"opinion_citations.citations_unlinked", "opinion_citations.citation_links", "legalhist.cap_jurisdiction_codes"} {
				if _, err := db.Exec(ctx, "SELECT 1 FROM "+table+" LIMIT 0"); err != nil {
					return fmt.Errorf("the opinion_citations ledger is not available (run make db-up?): %w", err)
				}
			}
			return nil
		},
		stream: `
		SELECT cu.id, cu.raw, cu.volume, cu.reporter_abbr, cu.page, cu.year, k.decision_year,
		       COALESCE(jc.jurisdiction, ''), COALESCE(cu.case_name, ''), COALESCE(cu.case_name_source, '')
		FROM opinion_citations.citations_unlinked cu
		LEFT JOIN cap.cases k ON k.id = cu.cap_case
		LEFT JOIN legalhist.cap_jurisdiction_codes jc ON jc.cap_jurisdiction = k.jurisdiction
		WHERE NOT EXISTS (
			SELECT 1 FROM opinion_citations.citation_links cl WHERE cl.citation_id = cu.id
		)
		`,
		insert: linksInsertSQL("opinion_citations.citation_links"),
		scan: func(rows pgx.Rows, c *UnlinkedCitation) error {
			return rows.Scan(&c.ID, &c.Raw, &c.Volume, &c.ReporterAbbr, &c.Page, &c.Year, &c.SourceYear, &c.SourceJurisdiction, &c.CaseName, &c.CaseNameSource)
		},
	}
}

// linksInsertSQL is the insert every corpus's SaveLinkResults runs, against its
// own citation_links table. Every such table has PRIMARY KEY (citation_id), so
// the ON CONFLICT clause holds for all of them.
func linksInsertSQL(table string) string {
	return `
	INSERT INTO ` + table + `
		(citation_id, status, match_tier, cap_case_id, code_reporter_id, er_case_id, stub_cite, cite_cleaned, cite_normalized, cite_linked, name_check, reporter_standard, stub_candidate)
	SELECT u.citation_id::uuid, u.status, u.match_tier, u.cap_case_id, u.code_reporter_id, u.er_case_id, u.stub_cite, u.cite_cleaned, u.cite_normalized, u.cite_linked, u.name_check, u.reporter_standard, u.stub_candidate
	FROM unnest($1::text[], $2::text[], $3::text[], $4::bigint[], $5::bigint[], $6::text[], $7::text[], $8::text[], $9::text[], $10::text[], $11::text[], $12::text[], $13::text[])
		AS u(citation_id, status, match_tier, cap_case_id, code_reporter_id, er_case_id, stub_cite, cite_cleaned, cite_normalized, cite_linked, name_check, reporter_standard, stub_candidate)
	ON CONFLICT (citation_id) DO NOTHING`
}

// stubsInsertSQL registers the stub cases a batch of results links to, in
// legalhist.stub_cases, which both corpora share. A stub another batch or the
// other corpus already registered is left as it is, with the created_at of
// its first registration. The rows go in in the order of their key: two
// batches that insert the same stubs in different orders could each wait on a
// row the other holds.
const stubsInsertSQL = `
	INSERT INTO legalhist.stub_cases (cite, reporter_standard, vol_year, volume, page)
	SELECT u.cite, u.reporter_standard, u.vol_year, u.volume, u.page
	FROM unnest($1::text[], $2::text[], $3::integer[], $4::integer[], $5::integer[])
		AS u(cite, reporter_standard, vol_year, volume, page)
	ORDER BY u.cite
	ON CONFLICT DO NOTHING`

// streamPlanSQL is run before the stream query, in its transaction; see
// StreamUnprocessedCitations.
const streamPlanSQL = `SET LOCAL enable_nestloop = off`

// StreamUnprocessedCitations runs a single anti-join over the whole
// citations_unlinked table, streaming every citation not yet in citation_links
// to fn in batches of at most batchSize.
//
// This replaces the old cursor-paginated fetch. That approach ran one
// LIMIT-bounded anti-join per batch; because the inner citation_links index
// scan had no lower bound, each of the ~12,500 batches re-scanned an
// ever-growing prefix of the 62M-row citation_links index to fast-forward to
// the cursor. The total work was quadratic in the table size and dominated the
// 13-hour runtime. One streaming pass scans each index once instead.
//
// The query holds a single connection (and a consistent snapshot) open for the
// duration of the stream, so the set delivered is exactly the citations that
// were unprocessed when the query began — concurrent inserts by the worker
// connections are invisible to it. Callers MUST apply backpressure inside fn;
// the whole table is read as fast as fn accepts batches.
//
// The query runs in a read-only transaction with nested loops turned off
// (streamPlanSQL), so the planner must use the hash anti-join that reads
// citation_links once. The stream is planned once, when it starts, and in a
// relink that is seconds after TRUNCATE citation_links, when the statistics
// say the table is empty and a nested loop that rescans it for every citation
// looks cheapest. Then every probe rescans a table the workers are filling,
// and the run slows without limit: on 2026-10-24 job 2920626 fell from 1,066
// to 99 rows a second and linked 344,000 citations in its hour, where the
// resubmitted job, planned after autovacuum had analyzed the table, linked the
// other 54.2M in six minutes.
func (s *CorpusStore) StreamUnprocessedCitations(ctx context.Context, batchSize int, fn func([]UnlinkedCitation) error) error {
	if err := s.Prepare(ctx); err != nil {
		return fmt.Errorf("preparing to stream unprocessed citations: %w", err)
	}
	tx, err := s.DB.BeginTx(ctx, pgx.TxOptions{AccessMode: pgx.ReadOnly})
	if err != nil {
		return fmt.Errorf("opening the stream's transaction: %w", err)
	}
	// Nothing is written in it, so a rollback is the end of it either way.
	defer func() { _ = tx.Rollback(context.Background()) }()
	if _, err := tx.Exec(ctx, streamPlanSQL); err != nil {
		return fmt.Errorf("setting the stream's plan: %w", err)
	}
	rows, err := tx.Query(ctx, s.stream)
	if err != nil {
		return fmt.Errorf("streaming unprocessed citations: %w", err)
	}
	defer rows.Close()

	batch := make([]UnlinkedCitation, 0, batchSize)
	for rows.Next() {
		var c UnlinkedCitation
		if err := s.scan(rows, &c); err != nil {
			return fmt.Errorf("scanning unlinked citation: %w", err)
		}
		batch = append(batch, c)
		if len(batch) >= batchSize {
			if err := fn(batch); err != nil {
				return err
			}
			batch = make([]UnlinkedCitation, 0, batchSize)
		}
	}
	if err := rows.Err(); err != nil {
		return fmt.Errorf("iterating unlinked citations: %w", err)
	}
	if len(batch) > 0 {
		if err := fn(batch); err != nil {
			return err
		}
	}
	return nil
}

// SaveLinkResults batch-inserts multiple link results in a single statement.
//
// Rather than build a VALUES list with up to batchSize*10 placeholders (which
// runs into Postgres's 65535-parameter limit at large batch sizes and forces
// the server to parse a huge statement on every batch), it passes one array per
// column and expands them server-side with unnest(). That is a fixed
// 13-parameter statement regardless of batch size, so it parses/plans cheaply
// and keeps the wire payload compact. citation_id is sent as text[] and cast to
// uuid in SQL to avoid relying on driver-side uuid-array encoding.
//
// An empty MatchTier is sent as SQL NULL: the skip statuses reach no tier, and a
// NULL keeps them out of every tier aggregate instead of inventing a bucket for
// them.
//
// The stub cases the linker made for the batch (LinkResult.Stub, issue #533)
// are registered first, in a statement of their own, so that no link is ever
// saved before the stub it points at. If the links then fail to save, the
// stubs stay, pointed at by nothing until the batch is linked again; a stub
// no row points at is what make db-stubs prunes.
//
// A link to a stub the linker made also records the stub's cite as
// stub_candidate. The link is provisional: make db-stubs counts the
// citations of each candidate across both corpora and sends the links to a
// stub cited fewer than five times back to no_match, leaving stub_candidate
// in place, which is how it finds them again when the count reaches five.
func (s *CorpusStore) SaveLinkResults(ctx context.Context, results []*LinkResult) error {
	if s.insert == "" {
		return ErrNoCorpus
	}
	if len(results) == 0 {
		return nil
	}
	if err := s.registerStubs(ctx, results); err != nil {
		return err
	}

	ids := make([]string, len(results))
	statuses := make([]string, len(results))
	tiers := make([]*string, len(results))
	capIDs := make([]*int64, len(results))
	codeIDs := make([]*int64, len(results))
	erIDs := make([]*string, len(results))
	stubs := make([]*string, len(results))
	cleaned := make([]*string, len(results))
	normalized := make([]*string, len(results))
	linked := make([]*string, len(results))
	nameChecks := make([]*string, len(results))
	reporters := make([]*string, len(results))
	candidates := make([]*string, len(results))
	for i, r := range results {
		ids[i] = r.CitationID.String()
		statuses[i] = r.Status
		if r.MatchTier != "" {
			tiers[i] = &r.MatchTier
		}
		capIDs[i] = r.CAPCaseID
		codeIDs[i] = r.CodeReporterID
		erIDs[i] = r.ERCaseID
		stubs[i] = r.StubCite
		cleaned[i] = r.CiteCleaned
		normalized[i] = r.CiteNormalized
		linked[i] = r.CiteLinked
		if r.NameCheck != "" {
			nameChecks[i] = &r.NameCheck
		}
		reporters[i] = r.ReporterStandard
		if r.Stub != nil {
			candidates[i] = &r.Stub.Cite
		}
	}

	_, err := s.DB.Exec(ctx, s.insert, ids, statuses, tiers, capIDs, codeIDs, erIDs, stubs, cleaned, normalized, linked, nameChecks, reporters, candidates)
	if err != nil {
		return fmt.Errorf("batch saving %d link results: %w", len(results), err)
	}
	return nil
}

// registerStubs inserts the stub cases the results link to into the registry,
// each once.
func (s *CorpusStore) registerStubs(ctx context.Context, results []*LinkResult) error {
	seen := make(map[string]struct{})
	var cites, reporters []string
	var volYears, volumes []*int
	var pages []int
	for _, r := range results {
		if r.Stub == nil {
			continue
		}
		if _, ok := seen[r.Stub.Cite]; ok {
			continue
		}
		seen[r.Stub.Cite] = struct{}{}
		cites = append(cites, r.Stub.Cite)
		reporters = append(reporters, r.Stub.ReporterStandard)
		volYears = append(volYears, r.Stub.VolYear)
		volumes = append(volumes, r.Stub.Volume)
		pages = append(pages, r.Stub.Page)
	}
	if len(cites) == 0 {
		return nil
	}
	if _, err := s.DB.Exec(ctx, stubsInsertSQL, cites, reporters, volYears, volumes, pages); err != nil {
		return fmt.Errorf("registering %d stub cases: %w", len(cites), err)
	}
	return nil
}
