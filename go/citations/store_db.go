package citations

import (
	"context"
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

// DBStore is a database store for citation objects: the reporter tables a
// detector builds its detectors from, and the citations_unlinked table its
// detections go to. Which corpus's table that is comes from the constructor;
// everything else is the same for the treatises and the CAP opinions.
type DBStore struct {
	DB *pgxpool.Pool
	// insert is the statement SaveCitations runs. Empty means the MOML table,
	// so a store built as a bare literal behaves as it always did.
	insert string
}

// NewDBStore returns the store over moml_citations, the citations
// cite-detector-moml finds on the pages of the treatises.
func NewDBStore(db *pgxpool.Pool) *DBStore {
	return &DBStore{
		DB:     db,
		insert: insertMOMLCitations,
	}
}

// NewOpinionDBStore returns the store over opinion_citations, the citations
// cite-detector-cap finds in the text of CAP opinions (issue #74). The
// documents it saves must be *sources.CAPOpinion: their ParentID and ID are
// the citing case's and the opinion's ids, which the statement casts to
// bigint, so a treatise page handed to this store fails at the cast rather
// than being written under the wrong key.
func NewOpinionDBStore(db *pgxpool.Pool) *DBStore {
	return &DBStore{
		DB:     db,
		insert: insertOpinionCitations,
	}
}

// insertMOMLCitations and insertOpinionCitations are the two shapes of the
// insert SaveCitations runs: the same ten arrays and created_at scalar,
// expanded with unnest, into the corpus's citations_unlinked. The MOML table
// keys a page by two strings; the opinion table keys an opinion and its case
// by bigint ids, cast from the strings the Document interface carries the way
// the id is cast to uuid. Both rely on a bare ON CONFLICT DO NOTHING covering
// the primary key and the unique index citations_unlinked_uq alike.
const (
	insertMOMLCitations = `
	INSERT INTO moml_citations.citations_unlinked
		(id, moml_treatise, moml_page, raw, volume, reporter_abbr, page, year, case_name, case_name_source, created_at)
	SELECT u.id::uuid, u.moml_treatise, u.moml_page, u.raw, u.volume, u.reporter_abbr, u.page, u.year, u.case_name, u.case_name_source, $11
	FROM unnest($1::text[], $2::text[], $3::text[], $4::text[], $5::int4[], $6::text[], $7::int4[], $8::int4[], $9::text[], $10::text[])
		AS u(id, moml_treatise, moml_page, raw, volume, reporter_abbr, page, year, case_name, case_name_source)
	ON CONFLICT DO NOTHING;
	`
	insertOpinionCitations = `
	INSERT INTO opinion_citations.citations_unlinked
		(id, cap_case, cap_opinion, raw, volume, reporter_abbr, page, year, case_name, case_name_source, created_at)
	SELECT u.id::uuid, u.cap_case::bigint, u.cap_opinion::bigint, u.raw, u.volume, u.reporter_abbr, u.page, u.year, u.case_name, u.case_name_source, $11
	FROM unnest($1::text[], $2::text[], $3::text[], $4::text[], $5::int4[], $6::text[], $7::int4[], $8::int4[], $9::text[], $10::text[])
		AS u(id, cap_case, cap_opinion, raw, volume, reporter_abbr, page, year, case_name, case_name_source)
	ON CONFLICT DO NOTHING;
	`
)

// SaveCitation saves a single citation to the database.
func (r *DBStore) SaveCitation(ctx context.Context, c *Citation) error {
	return r.SaveCitations(ctx, []*Citation{c})
}

// SaveCitations inserts a document's worth of citations in one statement, into
// the corpus's citations_unlinked table the store was built for.
//
// Rather than build a VALUES list, which would grow the statement with the
// batch and run into Postgres's 65535-parameter limit, it passes one array per
// column and expands them server-side with unnest(), the same shape
// SaveLinkResults uses. That is a fixed 8-parameter statement whatever the
// batch size. The id is sent as text[] and cast to uuid in SQL rather than
// relying on driver-side uuid-array encoding, and created_at is a single scalar
// because every citation in a batch comes off the same page at the same moment.
// The year is NULL for every citation but a YearDetector's.
//
// Duplicates are collapsed twice over. citationKey drops them inside the batch,
// on exactly the columns of the citations_unlinked_uq unique index, and the
// bare ON CONFLICT DO NOTHING -- no conflict target, so it covers the primary
// key and that index alike -- drops any that collide with rows already in the
// table. Both are needed: detectors legitimately produce identical spans for one
// citation (two abbreviations that are prefixes of one another), and a re-run
// over a page already scanned must not fail.
func (r *DBStore) SaveCitations(ctx context.Context, cites []*Citation) error {
	if len(cites) == 0 {
		return nil
	}

	seen := make(map[string]struct{}, len(cites))
	ids := make([]string, 0, len(cites))
	// The citing document and its parent as the Document interface carries
	// them: a page and its treatise, or an opinion and its case.
	parents := make([]string, 0, len(cites))
	docs := make([]string, 0, len(cites))
	raws := make([]string, 0, len(cites))
	volumes := make([]*int32, 0, len(cites))
	abbrs := make([]string, 0, len(cites))
	pageNums := make([]int32, 0, len(cites))
	years := make([]*int32, 0, len(cites))
	// The case name and how it was found (issue #387); both NULL when the
	// scan found nothing, which the table's check constraint requires.
	caseNames := make([]*string, 0, len(cites))
	caseNameSources := make([]*string, 0, len(cites))

	for _, c := range cites {
		k := citationKey(c)
		if _, dup := seen[k]; dup {
			continue
		}
		seen[k] = struct{}{}

		ids = append(ids, c.ID.String())
		parents = append(parents, c.Source.ParentID())
		docs = append(docs, c.Source.ID())
		raws = append(raws, c.Raw)
		if c.Volume == nil {
			volumes = append(volumes, nil)
		} else {
			v := int32(*c.Volume)
			volumes = append(volumes, &v)
		}
		abbrs = append(abbrs, c.ReporterAbbr)
		pageNums = append(pageNums, int32(c.Page))
		if c.Year == nil {
			years = append(years, nil)
		} else {
			y := int32(*c.Year)
			years = append(years, &y)
		}
		if c.CaseName == "" {
			caseNames = append(caseNames, nil)
			caseNameSources = append(caseNameSources, nil)
		} else {
			name, source := c.CaseName, c.CaseNameSource
			caseNames = append(caseNames, &name)
			caseNameSources = append(caseNameSources, &source)
		}
	}

	insert := r.insert
	if insert == "" {
		insert = insertMOMLCitations
	}
	_, err := r.DB.Exec(ctx, insert, ids, parents, docs, raws, volumes, abbrs, pageNums, years, caseNames, caseNameSources, time.Now())
	if err != nil {
		return fmt.Errorf("batch saving %d citations: %w", len(ids), err)
	}
	return nil
}

// citationKey is the key of the citations_unlinked_uq unique index --
// (moml_treatise, moml_page, COALESCE(volume, -1), reporter_abbr, page,
// COALESCE(year, -1)) -- so that dropping duplicates in Go removes exactly the
// rows the database would have refused. The NUL separator cannot occur in any
// part, so no two distinct citations can share a key.
func citationKey(c *Citation) string {
	vol := "-1"
	if c.Volume != nil {
		vol = strconv.Itoa(*c.Volume)
	}
	year := "-1"
	if c.Year != nil {
		year = strconv.Itoa(*c.Year)
	}
	return strings.Join([]string{
		c.Source.ParentID(), c.Source.ID(), vol, c.ReporterAbbr, strconv.Itoa(c.Page), year,
	}, "\x00")
}

// GetSingleVolReporterAbbrs returns one row per (reporter_standard, spelling)
// pair for every single-volume reporter: the reporter_standard itself and every
// alt_abbr registered for it in legalhist.reporters_abbreviations. Each pair
// becomes one volume-less detector (NewSingleVolDetector), which records the
// spelling it matched rather than the reporter it was built from;
// legalhist.whitelist decides the reporter at link time.
//
// An alt_abbr that is itself some reporter's reporter_standard is left out: a
// standard spelling always trumps an alternative one (issue #289). A
// volume-less detector for "Cal.", built because Calthrop's Reports listed it
// as an alternate, finds "Cal. 123" wherever it appears, and the whitelist then
// routes the spelling to the California Reports, where a citation without a
// volume is never right. The rows stay in the table; the NOT EXISTS is the one
// the seed migrations apply to new rows. Where the owning reporter is itself
// single-volume ("Phil." beside "Phil. Eq."), its own detector still looks for
// the spelling, so those detections are unchanged.
func (r *DBStore) GetSingleVolReporterAbbrs(ctx context.Context) ([]SingleVolReporter, error) {
	query := `
	SELECT r.reporter_standard, r.reporter_standard AS abbr
	  FROM legalhist.reporters r
	 WHERE r.single_vol = true
	UNION
	SELECT r.reporter_standard, ra.alt_abbr
	  FROM legalhist.reporters r
	  JOIN legalhist.reporters_abbreviations ra
	    ON ra.reporter_standard = r.reporter_standard
	 WHERE r.single_vol = true
	   AND NOT EXISTS (
	     SELECT 1 FROM legalhist.reporters r2
	     WHERE r2.reporter_standard = ra.alt_abbr
	   );
	`
	var reporters []SingleVolReporter

	rows, err := r.DB.Query(ctx, query)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	for rows.Next() {
		var sv SingleVolReporter
		if err := rows.Scan(&sv.Standard, &sv.Abbr); err != nil {
			return nil, err
		}
		reporters = append(reporters, sv)
	}
	// This slice gates every single-volume detector, so a mid-stream failure
	// that returned a short list and a nil error would quietly scan the corpus
	// with only some of them (issue #285).
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterating single volume reporters: %w", err)
	}

	return reporters, nil
}

// GetYearCitedReporterAbbrs returns one row per (reporter_standard, spelling)
// pair for every reporter with cited_by_year_from set. The spellings come from the
// whitelist rather than from reporters_abbreviations, because the year detector
// has to match the citation as the OCR rendered it -- "K.B.", "K. B.", "I. B."
// -- and the whitelist is where those renderings are recorded. Junk spellings
// are left out; the whitelist would reject what they found anyway.
func (r *DBStore) GetYearCitedReporterAbbrs(ctx context.Context) ([]YearCitedReporter, error) {
	query := `
	SELECT w.reporter_standard, w.reporter_found, r.cited_by_year_from
	  FROM legalhist.whitelist w
	  JOIN legalhist.reporters r ON r.reporter_standard = w.reporter_standard
	 WHERE r.cited_by_year_from IS NOT NULL
	   AND w.junk = false
	 ORDER BY w.reporter_standard, w.reporter_found;
	`
	rows, err := r.DB.Query(ctx, query)
	if err != nil {
		return nil, fmt.Errorf("querying year-cited reporters: %w", err)
	}
	defer rows.Close()

	var reporters []YearCitedReporter
	for rows.Next() {
		var yc YearCitedReporter
		if err := rows.Scan(&yc.Standard, &yc.Abbr, &yc.From); err != nil {
			return nil, fmt.Errorf("scanning year-cited reporter: %w", err)
		}
		reporters = append(reporters, yc)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterating year-cited reporters: %w", err)
	}
	return reporters, nil
}
