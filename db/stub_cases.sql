-- Tidy legalhist.stub_cases, the registry of cases no source holds (issue
-- #248), after the linkers have run: delete the stubs nothing points at any
-- more, and report what the registry holds.
--
-- Run with `make db-stubs`, which scripts/pipeline.sh does once both corpora
-- are linked. It needs write access (LAW_DBSTR), takes about a minute, and is
-- safe to repeat.
--
-- The linkers make the registry themselves (issue #533). A citation with a
-- volume and a page whose reporter is in no source links to a stub, and the
-- linker writes the stub's row before it saves the link: cite-linker for the
-- treatises (moml_citations) and cite-linker-cap for the CAP opinions
-- (opinion_citations) write to the one table. go/linker/stubs.go has the
-- rule. So there is nothing to build here. Until 2026-12 this script built
-- the registry from the misses of a first linker pass, keeping the strings
-- cited five times or more, and a second pass linked to it: linker, stubs,
-- truncate, linker again, for each corpus, and then once more for the other
-- corpus because the registry is shared.
--
-- What is left is the pruning. A relink can stop pointing at a stub: its
-- reporter gained a source, its spelling was read another way, the citation
-- is no longer detected. The linker never reads the registry back (it reads
-- only the stubs someone identified), so such a stub does no harm; it is only
-- a case nothing cites. This deletes it, unless it is one of the stubs kept
-- on purpose:
--
--   * a stub with metadata (legalhist.stub_case_metadata): a case someone
--     identified (issues #459 and #464). Its foreign key would reject the
--     delete anyway.
--   * a stub a link Claude made by reading a page points at
--     (moml_citations.llm_links, issue #439), likewise.
--
-- Nothing is pruned unless both ledgers are fully linked. Between a TRUNCATE
-- of citation_links and the end of the linker run that follows, most stubs
-- have no link yet, and pruning them would only make the linker write them
-- again with a new created_at; and beside a running linker a stub could be
-- deleted in the moment between its row and its link. The test is that each
-- ledger has as many rows in citation_links as in citations_unlinked.
--
-- The registry records identity only (issue #320): the cite string, the
-- reporter, vol_year, volume and page, and when the row was first made. How
-- often a stub is cited is not stored, and nothing here applies a threshold:
-- most stubs are cited once or twice, and many of those are misread numbers.
-- Whoever reads the registry counts a stub's links and takes the stubs cited
-- often. db/queries/stub-case-threshold.sql measures what a threshold buys:
-- on the reporters where the truth is known, 67% of the strings cited five
-- times or more are the first pages of cases.

\set ON_ERROR_STOP on
SET statement_timeout = '1h';

-- 1. Are both ledgers fully linked?
SELECT (SELECT count(*) FROM moml_citations.citations_unlinked)    AS moml_citations,
       (SELECT count(*) FROM moml_citations.citation_links)        AS moml_links,
       (SELECT count(*) FROM opinion_citations.citations_unlinked) AS cap_citations,
       (SELECT count(*) FROM opinion_citations.citation_links)     AS cap_links
\gset
\echo MOML: :moml_links of :moml_citations citations linked. CAP: :cap_links of :cap_citations.
SELECT (:moml_citations = :moml_links AND :cap_citations = :cap_links) AS fully_linked
\gset

-- 2. Prune the stubs nothing points at.
\if :fully_linked
    WITH pruned AS (
        DELETE FROM legalhist.stub_cases s
        WHERE NOT EXISTS (SELECT 1 FROM moml_citations.citation_links cl WHERE cl.stub_cite = s.cite)
          AND NOT EXISTS (SELECT 1 FROM opinion_citations.citation_links cl WHERE cl.stub_cite = s.cite)
          AND NOT EXISTS (SELECT 1 FROM legalhist.stub_case_metadata m WHERE m.cite = s.cite)
          AND NOT EXISTS (SELECT 1 FROM moml_citations.llm_links l WHERE l.stub_cite = s.cite)
        RETURNING 1
    )
    SELECT count(*) AS pruned FROM pruned;
    ANALYZE legalhist.stub_cases;
\else
    \echo A ledger is not fully linked, so no stub was pruned. Run the linkers, then make db-stubs again.
\endif

-- 3. What the registry holds, by how often each stub is cited in the two
--    ledgers together. "uncited" are the stubs kept without a link: the ones
--    with metadata or a reading by Claude, and, when nothing was pruned, the
--    ones a relink left behind.
WITH cited AS (
    SELECT stub_cite, count(*) AS n
    FROM (SELECT stub_cite FROM moml_citations.citation_links WHERE stub_cite IS NOT NULL
          UNION ALL
          SELECT stub_cite FROM opinion_citations.citation_links WHERE stub_cite IS NOT NULL) l
    GROUP BY stub_cite
)
SELECT count(*)                                   AS stubs,
       count(DISTINCT s.reporter_standard)        AS reporters,
       count(*) FILTER (WHERE c.n IS NULL)        AS uncited,
       count(*) FILTER (WHERE c.n = 1)            AS cited_once,
       count(*) FILTER (WHERE c.n BETWEEN 2 AND 4) AS cited_2_to_4,
       count(*) FILTER (WHERE c.n >= 5)           AS cited_5_or_more,
       (SELECT count(*) FROM legalhist.stub_case_metadata) AS identified
FROM legalhist.stub_cases s
LEFT JOIN cited c ON c.stub_cite = s.cite;

-- 4. Links that point at no stub, per ledger. There should be none: the
--    linker writes a stub before the link to it. A count here means a stub
--    was deleted or renamed under its links, by hand or by a migration, and
--    a relink of that corpus (scripts/pipeline.sh --corpus NAME --from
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
