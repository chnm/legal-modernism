-- Settle legalhist.stub_cases, the registry of cases no source holds (issue
-- #248), after the linkers have run: apply the rule that a stub is a string
-- cited five times or more, delete the registry rows nothing points at, and
-- report what the registry holds.
--
-- Run with `make db-stubs`, which scripts/pipeline.sh does once both corpora
-- are linked. It needs write access (LAW_DBSTR), takes a few minutes, and is
-- safe to repeat: a second run changes nothing.
--
-- The linkers make the registry themselves (issue #533). A citation with a
-- volume and a page whose reporter is in no source links to a stub, and the
-- linker writes the stub's row before it saves the link: cite-linker for the
-- treatises (moml_citations) and cite-linker-cap for the CAP opinions
-- (opinion_citations) write to the one table. go/linker/stubs.go has the
-- rule. So there is nothing to build here, and each corpus is linked once.
-- Until 2026-12 this script built the registry from the misses of a first
-- linker pass, keeping the strings cited five times or more, and a second
-- pass linked to it: linker, stubs, truncate, linker again, for each corpus,
-- and then once more for the other corpus because the registry is shared.
--
-- The threshold is kept, and applied here to the links instead (step 2). The
-- linker cannot know how often a string is cited, so it links every such
-- citation and records the stub it made as the row's stub_candidate. This
-- script counts each candidate's citations and sets the links to a stub
-- cited fewer than :threshold times back to no_match at reporter_absent,
-- which is what the linker would have written had the stub not existed;
-- stub_candidate stays on the row. Where a candidate has reached the
-- threshold since (new citations, the other corpus relinked), the rows taken
-- back are linked again. Both are plain updates keyed on stub_candidate, so
-- the result depends only on what the two ledgers hold now, not on the order
-- or the number of the runs that got them there.
--
-- The count is the one the registry was always built on:
--
--   * the citations of both corpora together (issue #346);
--   * an edition the database holds in several copies (moml.editions.copy_of,
--     issue #402) counted once, by its official copy: a string one book cites
--     is not a recurring string because the book was scanned twice;
--   * :threshold citations or more, 5 by default (make db-stubs
--     STUB_THRESHOLD=n). db/queries/stub-case-threshold.sql is how five was
--     sized: on the reporters where the truth is known, 67% of the strings
--     cited five times or more are the first pages of cases.
--
-- A stub someone identified is linked to however seldom it is cited: one
-- with metadata (legalhist.stub_case_metadata, issues #459 and #464), or one
-- a link Claude made by reading a page points at (moml_citations.llm_links,
-- issue #439).
--
-- The registry row of a string below the threshold is not deleted. It costs
-- nothing, the linker would only write it again on the next relink, and
-- nothing reads the registry for what counts as a stub: that is what
-- citation_links.stub_cite points at. Step 3 deletes only the rows nothing
-- refers to at all, neither a stub_cite nor a stub_candidate, which a relink
-- leaves behind when a reporter gained a source, a spelling was read another
-- way, or a citation is no longer detected.
--
-- Nothing is changed unless both ledgers are fully linked: each has as many
-- rows in citation_links as in citations_unlinked. Between a TRUNCATE of
-- citation_links and the end of the linker run that follows, the counts are
-- of half a corpus, and beside a running linker a registry row could be
-- deleted in the moment between its insert and its link.
--
-- The registry records identity only (issue #320): the cite string, the
-- reporter, vol_year, volume and page, and when the row was first made.

\set ON_ERROR_STOP on
SET statement_timeout = '2h';
\if :{?threshold}
\else
    \set threshold 5
\endif

-- 1. Are both ledgers fully linked?
SELECT (SELECT count(*) FROM moml_citations.citations_unlinked)    AS moml_citations,
       (SELECT count(*) FROM moml_citations.citation_links)        AS moml_links,
       (SELECT count(*) FROM opinion_citations.citations_unlinked) AS cap_citations,
       (SELECT count(*) FROM opinion_citations.citation_links)     AS cap_links
\gset
\echo MOML: :moml_links of :moml_citations citations linked. CAP: :cap_links of :cap_citations.
SELECT (:moml_citations = :moml_links AND :cap_citations = :cap_links) AS fully_linked
\gset

\if :fully_linked

    -- 2. The threshold. stub_counts is how often each string is cited: the
    --    rows whose candidate it is, linked or taken back, and the links to
    --    it that have no candidate (a link to an identified stub, or one
    --    made before the linker recorded candidates).
    CREATE TEMP TABLE stub_counts AS
    SELECT cite, sum(n)::integer AS n
    FROM (
        SELECT coalesce(cl.stub_candidate, cl.stub_cite) AS cite, count(*) AS n
        FROM moml_citations.citation_links cl
        JOIN moml_citations.citations_unlinked cu ON cu.id = cl.citation_id
        WHERE (cl.stub_candidate IS NOT NULL OR cl.stub_cite IS NOT NULL)
          AND cu.moml_treatise NOT IN (SELECT v.psmid
                                       FROM moml.volumes v
                                       JOIN moml.editions e ON e.bibliographicid = v.bibliographicid
                                       WHERE e.copy_of IS NOT NULL)
        GROUP BY 1
        UNION ALL
        SELECT coalesce(cl.stub_candidate, cl.stub_cite), count(*)
        FROM opinion_citations.citation_links cl
        WHERE cl.stub_candidate IS NOT NULL OR cl.stub_cite IS NOT NULL
        GROUP BY 1
    ) c
    GROUP BY cite;

    --    stub_kept is the strings that are stubs: cited often enough, or
    --    identified.
    CREATE TEMP TABLE stub_kept AS
    SELECT cite FROM stub_counts WHERE n >= :threshold
    UNION
    SELECT cite FROM legalhist.stub_case_metadata
    UNION
    SELECT stub_cite FROM moml_citations.llm_links WHERE stub_cite IS NOT NULL;
    CREATE UNIQUE INDEX ON stub_kept (cite);
    ANALYZE stub_counts;
    ANALYZE stub_kept;

    --    Take back the links to the rest. The row becomes what the linker
    --    writes for a miss in a reporter no source holds: the tier is the
    --    linker's own test of which route the reporter takes
    --    (LoadWhitelist, go/citations/linker_store_db.go).
    WITH taken_back AS (
        UPDATE moml_citations.citation_links cl
        SET status = 'no_match',
            match_tier = CASE WHEN (SELECT r.jurisdiction LIKE 'uk%' FROM legalhist.reporters r
                                    WHERE r.reporter_standard = cl.reporter_standard)
                              THEN 'uk_reporter_absent' ELSE 'us_reporter_absent' END,
            stub_cite = NULL,
            cite_linked = NULL
        WHERE cl.stub_candidate IS NOT NULL
          AND cl.status = 'linked_stub'
          AND NOT EXISTS (SELECT 1 FROM stub_kept k WHERE k.cite = cl.stub_candidate)
        RETURNING 1
    ), linked_again AS (
        UPDATE moml_citations.citation_links cl
        SET status = 'linked_stub',
            match_tier = 'stub_direct',
            stub_cite = cl.stub_candidate,
            cite_linked = cl.stub_candidate
        WHERE cl.stub_candidate IS NOT NULL
          AND cl.status = 'no_match'
          AND EXISTS (SELECT 1 FROM stub_kept k WHERE k.cite = cl.stub_candidate)
        RETURNING 1
    )
    SELECT 'moml' AS ledger,
           (SELECT count(*) FROM taken_back)   AS links_taken_back,
           (SELECT count(*) FROM linked_again) AS linked_again;

    WITH taken_back AS (
        UPDATE opinion_citations.citation_links cl
        SET status = 'no_match',
            match_tier = CASE WHEN (SELECT r.jurisdiction LIKE 'uk%' FROM legalhist.reporters r
                                    WHERE r.reporter_standard = cl.reporter_standard)
                              THEN 'uk_reporter_absent' ELSE 'us_reporter_absent' END,
            stub_cite = NULL,
            cite_linked = NULL
        WHERE cl.stub_candidate IS NOT NULL
          AND cl.status = 'linked_stub'
          AND NOT EXISTS (SELECT 1 FROM stub_kept k WHERE k.cite = cl.stub_candidate)
        RETURNING 1
    ), linked_again AS (
        UPDATE opinion_citations.citation_links cl
        SET status = 'linked_stub',
            match_tier = 'stub_direct',
            stub_cite = cl.stub_candidate,
            cite_linked = cl.stub_candidate
        WHERE cl.stub_candidate IS NOT NULL
          AND cl.status = 'no_match'
          AND EXISTS (SELECT 1 FROM stub_kept k WHERE k.cite = cl.stub_candidate)
        RETURNING 1
    )
    SELECT 'cap' AS ledger,
           (SELECT count(*) FROM taken_back)   AS links_taken_back,
           (SELECT count(*) FROM linked_again) AS linked_again;

    -- 3. Prune the registry rows nothing refers to.
    WITH pruned AS (
        DELETE FROM legalhist.stub_cases s
        WHERE NOT EXISTS (SELECT 1 FROM moml_citations.citation_links cl WHERE cl.stub_cite = s.cite)
          AND NOT EXISTS (SELECT 1 FROM moml_citations.citation_links cl WHERE cl.stub_candidate = s.cite)
          AND NOT EXISTS (SELECT 1 FROM opinion_citations.citation_links cl WHERE cl.stub_cite = s.cite)
          AND NOT EXISTS (SELECT 1 FROM opinion_citations.citation_links cl WHERE cl.stub_candidate = s.cite)
          AND NOT EXISTS (SELECT 1 FROM legalhist.stub_case_metadata m WHERE m.cite = s.cite)
          AND NOT EXISTS (SELECT 1 FROM moml_citations.llm_links l WHERE l.stub_cite = s.cite)
        RETURNING 1
    )
    SELECT count(*) AS registry_rows_pruned FROM pruned;
    ANALYZE legalhist.stub_cases;

\else
    \echo A ledger is not fully linked, so nothing was changed: no link taken back or linked again, no registry row pruned. Run the linkers, then make db-stubs again.
\endif

-- 4. What the registry holds: the rows that are stubs, which a link points
--    at, with the citations linked to them, and the rows that are not.
WITH linked AS (
    SELECT stub_cite, count(*) AS n
    FROM (SELECT stub_cite FROM moml_citations.citation_links WHERE stub_cite IS NOT NULL
          UNION ALL
          SELECT stub_cite FROM opinion_citations.citation_links WHERE stub_cite IS NOT NULL) l
    GROUP BY stub_cite
)
SELECT count(*)                                           AS registry_rows,
       count(l.stub_cite)                                 AS stubs_linked_to,
       coalesce(sum(l.n), 0)                              AS citations_linked,
       count(*) FILTER (WHERE l.stub_cite IS NULL)        AS rows_not_linked_to,
       count(DISTINCT s.reporter_standard) FILTER (WHERE l.stub_cite IS NOT NULL) AS reporters,
       (SELECT count(*) FROM legalhist.stub_case_metadata) AS identified
FROM legalhist.stub_cases s
LEFT JOIN linked l ON l.stub_cite = s.cite;

-- 5. Links that point at no registry row, per ledger. There should be none:
--    the linker writes a stub before the link to it. A count here means a
--    stub was deleted or renamed under its links, by hand or by a migration,
--    and a relink of that corpus (scripts/pipeline.sh --corpus NAME --from
--    truncate-links) makes it again.
SELECT 'moml' AS ledger, count(*) AS links_without_a_stub
FROM moml_citations.citation_links cl
WHERE cl.status = 'linked_stub'
  AND NOT EXISTS (SELECT 1 FROM legalhist.stub_cases s WHERE s.cite = cl.stub_cite)
UNION ALL
SELECT 'cap', count(*)
FROM opinion_citations.citation_links cl
WHERE cl.status = 'linked_stub'
  AND NOT EXISTS (SELECT 1 FROM legalhist.stub_cases s WHERE s.cite = cl.stub_cite);
