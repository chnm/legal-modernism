-- migrate:up
SET ROLE = law_admin;

-- The reporter a citation was read as, recorded on its link (issues #530 and
-- #531).
--
-- Until #524 the reporter of a citation could be had from its spelling: the
-- row of legalhist.whitelist with that reporter_found. That is no longer so.
-- A spelling can link under its fallback_standard, under what it means in the
-- citing state (whitelist_state_readings), or under a reporter found by the
-- printed case name; and a spelling the whitelist does not list can be read
-- loosely as one it does, or by the case name alone. The whitelist join lays
-- the first kind of link to the wrong reporter, and loses the second kind
-- altogether. Two things went wrong by it after the re-run of 2026-12-18:
--
--   * db/stub_cases.sql took the stubs from fourteen reporters no source
--     holds, because a link under another reading of one of their spellings
--     counted as a link to them (#530);
--   * the linking dashboard's views left out 1.2 million linked citations of
--     the treatises, and the tiers cap_name_spelling and er_name_spelling
--     entirely (#531).
--
-- The linker now writes the reporter on the row, and everything that counts
-- citations by reporter reads it there.

ALTER TABLE moml_citations.citation_links
    ADD COLUMN IF NOT EXISTS reporter_standard text;
ALTER TABLE opinion_citations.citation_links
    ADD COLUMN IF NOT EXISTS reporter_standard text;

COMMENT ON COLUMN moml_citations.citation_links.reporter_standard IS 'The reporter the citation was read as (legalhist.reporters.reporter_standard): the one whose cascade made this link or this miss. Not always the reporter legalhist.whitelist lists the spelling for, since a spelling can be read as its fallback, as what it means in the citing state, loosely, or by the printed case name. A statute has its Stat. row; NULL for skipped_junk and skipped_not_whitelisted, which nothing read. Count citations by reporter with this, not through the whitelist (issues #530 and #531). No foreign key: like cite_cleaned it is as of the linker run that wrote the row.';
COMMENT ON COLUMN opinion_citations.citation_links.reporter_standard IS 'The reporter the citation was read as (legalhist.reporters.reporter_standard): the one whose cascade made this link or this miss. Not always the reporter legalhist.whitelist lists the spelling for, since a spelling can be read as its fallback, as what it means in the citing state, loosely, or by the printed case name. A statute has its Stat. row; NULL for skipped_junk and skipped_not_whitelisted, which nothing read. Count citations by reporter with this, not through the whitelist (issues #530 and #531). No foreign key: like cite_cleaned it is as of the linker run that wrote the row.';

-- Fill the column for the links already made, so that `make db-stubs` can run
-- on them without a relink first. Every row that went through a cascade has
-- cite_cleaned, which the linker builds from the reporter it read the citation
-- as: "{volume} {reporter_standard} {page}", the volume left off when the
-- citation has none, and "[year] " put before it for a reporter cited by year.
-- So the reporter is what is left when those are taken away. No
-- reporter_standard begins with a number and a space or ends with a space and
-- a number, which is what makes that exact; the check below fails the
-- migration if one ever does. A skipped_statute row has no cite_cleaned and
-- stays NULL until the next relink writes it.
--
-- This rewrites every row of both tables (56.6M and 9.6M on 2026-12-19), and
-- holds them locked while it does.
UPDATE moml_citations.citation_links
   SET reporter_standard = substring(cite_cleaned from '^(?:\[\d+\] )?(?:\d+ )?(.*) \d+$')
 WHERE cite_cleaned IS NOT NULL
   AND reporter_standard IS NULL;

UPDATE opinion_citations.citation_links
   SET reporter_standard = substring(cite_cleaned from '^(?:\[\d+\] )?(?:\d+ )?(.*) \d+$')
 WHERE cite_cleaned IS NOT NULL
   AND reporter_standard IS NULL;

DO $$
DECLARE
    bad text;
BEGIN
    SELECT string_agg(DISTINCT x.reporter_standard, ', ') INTO bad
    FROM (
        SELECT reporter_standard FROM moml_citations.citation_links
         WHERE cite_cleaned IS NOT NULL
        UNION
        SELECT reporter_standard FROM opinion_citations.citation_links
         WHERE cite_cleaned IS NOT NULL
    ) x
    WHERE NOT EXISTS (SELECT 1 FROM legalhist.reporters r
                       WHERE r.reporter_standard = x.reporter_standard);
    IF bad IS NOT NULL THEN
        RAISE EXCEPTION 'cite_cleaned did not give a reporter of legalhist.reporters for: %', bad;
    END IF;
    IF EXISTS (SELECT 1 FROM moml_citations.citation_links
                WHERE cite_cleaned IS NOT NULL AND reporter_standard IS NULL)
       OR EXISTS (SELECT 1 FROM opinion_citations.citation_links
                   WHERE cite_cleaned IS NOT NULL AND reporter_standard IS NULL) THEN
        RAISE EXCEPTION 'a cite_cleaned gave no reporter';
    END IF;
END
$$;

-- Chambers lists a reporter's citations by status and tier, from the counts
-- on the reporter's page. Made after the columns are filled, so that the
-- update above does not have to maintain it.
CREATE INDEX IF NOT EXISTS idx_citation_links_reporter
    ON moml_citations.citation_links USING btree (reporter_standard, status, match_tier);
CREATE INDEX IF NOT EXISTS idx_citation_links_reporter
    ON opinion_citations.citation_links USING btree (reporter_standard, status, match_tier);

-- The views that count citations by reporter. Each took the reporter from the
-- whitelist row of the spelling; each now takes it from the link. A citation
-- with no link row yet has been read as nothing, so it is counted, as before,
-- under the reporter its spelling is listed for: that is all "unprocessed"
-- can mean for a reporter, and it is zero once a run has finished.
--
-- All are built WITH NO DATA, like the other materialized views: `make
-- db-maintenance` finds and refreshes them.

-- One row per reporter, status and match tier, over every citation detected.
-- The reporter is NULL for the citations nothing read: skipped_junk,
-- skipped_not_whitelisted, and unprocessed citations of an unlisted spelling.
-- Summed by status the view now equals linking_dashboard_summary.
DROP VIEW IF EXISTS moml_citations.linking_tier_summary;
DROP MATERIALIZED VIEW IF EXISTS moml_citations.linking_dashboard_tiers;

CREATE MATERIALIZED VIEW IF NOT EXISTS moml_citations.linking_dashboard_tiers AS
 SELECT COALESCE(cl.reporter_standard, wl.reporter_standard) AS reporter_standard,
        cl.status,
        cl.match_tier,
        count(*) AS n
   FROM moml_citations.citations_unlinked cu
   LEFT JOIN moml_citations.citation_links cl ON cl.citation_id = cu.id
   LEFT JOIN legalhist.whitelist wl ON cl.citation_id IS NULL
                                   AND wl.reporter_found = cu.reporter_abbr
                                   AND wl.junk = false
  GROUP BY COALESCE(cl.reporter_standard, wl.reporter_standard), cl.status, cl.match_tier
  WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS linking_dashboard_tiers_uq
  ON moml_citations.linking_dashboard_tiers USING btree (reporter_standard, status, match_tier) NULLS NOT DISTINCT;

COMMENT ON MATERIALIZED VIEW moml_citations.linking_dashboard_tiers IS 'Every detected citation by the reporter it was read as (citation_links.reporter_standard), status and match tier. The reporter is NULL for citations nothing read (skipped_junk, skipped_not_whitelisted); a citation not yet linked is counted under the reporter its spelling is listed for (issue #531). Refreshed by make db-maintenance.';

-- The corpus-wide status x tier breakdown, of the citations that were read
-- as some reporter or are still to be linked. The two statuses that are
-- turned away before any probe carry no tier and are left out, as they
-- always were.
CREATE OR REPLACE VIEW moml_citations.linking_tier_summary AS
 SELECT COALESCE(status, 'unprocessed') AS status,
        match_tier,
        sum(n) AS n,
        round(100.0 * sum(n) / sum(sum(n)) OVER (PARTITION BY status), 2) AS pct_of_status
   FROM moml_citations.linking_dashboard_tiers
  WHERE status IS NULL
     OR status NOT IN ('skipped_junk', 'skipped_not_whitelisted')
  GROUP BY status, match_tier
  ORDER BY sum(n) DESC;

COMMENT ON VIEW moml_citations.linking_tier_summary IS 'Citations per status and match tier over the treatises, with each tier''s share of its status. Leaves out skipped_junk and skipped_not_whitelisted, which reach no tier (issue #531).';

DROP VIEW IF EXISTS opinion_citations.linking_tier_summary;
DROP MATERIALIZED VIEW IF EXISTS opinion_citations.linking_dashboard_tiers;

CREATE MATERIALIZED VIEW IF NOT EXISTS opinion_citations.linking_dashboard_tiers AS
 SELECT COALESCE(cl.reporter_standard, wl.reporter_standard) AS reporter_standard,
        cl.status,
        cl.match_tier,
        count(*) AS n
   FROM opinion_citations.citations_unlinked cu
   LEFT JOIN opinion_citations.citation_links cl ON cl.citation_id = cu.id
   LEFT JOIN legalhist.whitelist wl ON cl.citation_id IS NULL
                                   AND wl.reporter_found = cu.reporter_abbr
                                   AND wl.junk = false
  GROUP BY COALESCE(cl.reporter_standard, wl.reporter_standard), cl.status, cl.match_tier
  WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS linking_dashboard_tiers_uq
  ON opinion_citations.linking_dashboard_tiers USING btree (reporter_standard, status, match_tier) NULLS NOT DISTINCT;

COMMENT ON MATERIALIZED VIEW opinion_citations.linking_dashboard_tiers IS 'Every citation detected in the CAP opinions by the reporter it was read as (citation_links.reporter_standard), status and match tier; the twin of moml_citations.linking_dashboard_tiers (issues #347 and #531). Refreshed by make db-maintenance.';

CREATE OR REPLACE VIEW opinion_citations.linking_tier_summary AS
 SELECT COALESCE(status, 'unprocessed') AS status,
        match_tier,
        sum(n) AS n,
        round(100.0 * sum(n) / sum(sum(n)) OVER (PARTITION BY status), 2) AS pct_of_status
   FROM opinion_citations.linking_dashboard_tiers
  WHERE status IS NULL
     OR status NOT IN ('skipped_junk', 'skipped_not_whitelisted')
  GROUP BY status, match_tier
  ORDER BY sum(n) DESC;

COMMENT ON VIEW opinion_citations.linking_tier_summary IS 'Citations per status and match tier over the CAP corpus, with each tier''s share of its status; the twin of moml_citations.linking_tier_summary (issues #347 and #531).';

-- One row per reporter that is not a statute: its citations that linked,
-- failed to match, or have not been linked.
DROP MATERIALIZED VIEW IF EXISTS moml_citations.linking_dashboard_reporters;

CREATE MATERIALIZED VIEW IF NOT EXISTS moml_citations.linking_dashboard_reporters AS
 SELECT r.reporter_standard,
        count(*) FILTER (WHERE cl.status LIKE 'linked%') AS linked,
        count(*) FILTER (WHERE cl.status = 'no_match') AS no_match,
        count(*) FILTER (WHERE cl.status IS NULL) AS unprocessed,
        COALESCE(bool_or(r.jurisdiction LIKE 'uk:%'), false) AS uk
   FROM moml_citations.citations_unlinked cu
   LEFT JOIN moml_citations.citation_links cl ON cl.citation_id = cu.id
   LEFT JOIN legalhist.whitelist wl ON cl.citation_id IS NULL
                                   AND wl.reporter_found = cu.reporter_abbr
                                   AND wl.junk = false
   JOIN legalhist.reporters r ON r.reporter_standard = COALESCE(cl.reporter_standard, wl.reporter_standard)
  WHERE COALESCE(r.type, '') <> 'statute'
  GROUP BY r.reporter_standard
  WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS linking_dashboard_reporters_uq
  ON moml_citations.linking_dashboard_reporters USING btree (reporter_standard);

COMMENT ON MATERIALIZED VIEW moml_citations.linking_dashboard_reporters IS 'Linked, no_match and unprocessed citations per reporter, statutes left out, by the reporter each citation was read as (citation_links.reporter_standard, issue #531). Refreshed by make db-maintenance.';

DROP MATERIALIZED VIEW IF EXISTS opinion_citations.linking_dashboard_reporters;

CREATE MATERIALIZED VIEW IF NOT EXISTS opinion_citations.linking_dashboard_reporters AS
 SELECT r.reporter_standard,
        count(*) FILTER (WHERE cl.status LIKE 'linked%') AS linked,
        count(*) FILTER (WHERE cl.status = 'no_match') AS no_match,
        count(*) FILTER (WHERE cl.status IS NULL) AS unprocessed,
        COALESCE(bool_or(r.jurisdiction LIKE 'uk:%'), false) AS uk
   FROM opinion_citations.citations_unlinked cu
   LEFT JOIN opinion_citations.citation_links cl ON cl.citation_id = cu.id
   LEFT JOIN legalhist.whitelist wl ON cl.citation_id IS NULL
                                   AND wl.reporter_found = cu.reporter_abbr
                                   AND wl.junk = false
   JOIN legalhist.reporters r ON r.reporter_standard = COALESCE(cl.reporter_standard, wl.reporter_standard)
  WHERE COALESCE(r.type, '') <> 'statute'
  GROUP BY r.reporter_standard
  WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS linking_dashboard_reporters_uq
  ON opinion_citations.linking_dashboard_reporters USING btree (reporter_standard);

COMMENT ON MATERIALIZED VIEW opinion_citations.linking_dashboard_reporters IS 'Linked, no_match and unprocessed citations per reporter for the CAP corpus, by the reporter each citation was read as; the twin of moml_citations.linking_dashboard_reporters (issues #347 and #531). Refreshed by make db-maintenance.';

-- The cite strings most often left unmatched, by the reporter they were read
-- as when they missed.
DROP MATERIALIZED VIEW IF EXISTS moml_citations.citations_unmatched_top;

CREATE MATERIALIZED VIEW IF NOT EXISTS moml_citations.citations_unmatched_top AS
 SELECT cu.volume,
        COALESCE(cl.reporter_standard, wl.reporter_standard) AS reporter_standard,
        cu.page,
        count(*) AS n
   FROM moml_citations.citations_unlinked cu
   LEFT JOIN moml_citations.citation_links cl ON cl.citation_id = cu.id
   LEFT JOIN legalhist.whitelist wl ON cl.citation_id IS NULL
                                   AND wl.reporter_found = cu.reporter_abbr
                                   AND wl.junk = false
  WHERE (cl.citation_id IS NULL OR cl.status = 'no_match')
    AND COALESCE(cl.reporter_standard, wl.reporter_standard) IS NOT NULL
  GROUP BY cu.volume, COALESCE(cl.reporter_standard, wl.reporter_standard), cu.page
 HAVING count(*) >= 5
  ORDER BY count(*) DESC
  WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS citations_unmatched_top_uq
  ON moml_citations.citations_unmatched_top USING btree (volume, reporter_standard, page) NULLS NOT DISTINCT;
CREATE INDEX IF NOT EXISTS citations_unmatched_top_n_idx
  ON moml_citations.citations_unmatched_top USING btree (n DESC);
CREATE INDEX IF NOT EXISTS citations_unmatched_top_reporter_idx
  ON moml_citations.citations_unmatched_top USING btree (reporter_standard, n DESC);

COMMENT ON MATERIALIZED VIEW moml_citations.citations_unmatched_top IS 'The volume, reporter and page of citations that did not match or are not yet linked, five times or more, by the reporter each was read as (citation_links.reporter_standard, issue #531). Refreshed by make db-maintenance.';

-- Citations from each edition to each reporter.
DROP MATERIALIZED VIEW IF EXISTS moml_citations.edition_reporter_citations;

CREATE MATERIALIZED VIEW IF NOT EXISTS moml_citations.edition_reporter_citations AS
 SELECT v.bibliographicid,
        COALESCE(cl.reporter_standard, wl.reporter_standard) AS reporter_standard,
        count(*) AS cites,
        count(*) FILTER (WHERE cl.status LIKE 'linked%') AS linked
   FROM moml_citations.citations_unlinked cu
   JOIN moml.volumes v ON v.psmid = cu.moml_treatise
   LEFT JOIN moml_citations.citation_links cl ON cl.citation_id = cu.id
   LEFT JOIN legalhist.whitelist wl ON cl.citation_id IS NULL
                                   AND wl.reporter_found = cu.reporter_abbr
                                   AND wl.junk = false
  WHERE COALESCE(cl.reporter_standard, wl.reporter_standard) IS NOT NULL
  GROUP BY v.bibliographicid, COALESCE(cl.reporter_standard, wl.reporter_standard)
  WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS edition_reporter_citations_uq
  ON moml_citations.edition_reporter_citations USING btree (bibliographicid, reporter_standard);
CREATE INDEX IF NOT EXISTS edition_reporter_citations_reporter_idx
  ON moml_citations.edition_reporter_citations USING btree (reporter_standard, cites DESC);

COMMENT ON MATERIALIZED VIEW moml_citations.edition_reporter_citations IS 'Citations from each MOML edition to each reporter, by the reporter each citation was read as (citation_links.reporter_standard), with how many linked (issues #305 and #531). Refreshed by make db-maintenance.';

-- The cases reached through citations to each reporter.
DROP MATERIALIZED VIEW IF EXISTS moml_citations.reporter_case_citations;

CREATE MATERIALIZED VIEW IF NOT EXISTS moml_citations.reporter_case_citations AS
 WITH links AS (
     SELECT cl.reporter_standard,
            v.bibliographicid,
            CASE WHEN cl.cap_case_id IS NOT NULL THEN 'cap'
                 WHEN cl.er_case_id IS NOT NULL THEN 'er'
                 WHEN cl.code_reporter_id IS NOT NULL THEN 'code'
                 ELSE 'stub' END AS source,
            cl.cap_case_id,
            cl.er_case_id,
            cl.code_reporter_id,
            cl.stub_cite,
            count(*) AS cites
       FROM moml_citations.citation_links cl
       JOIN moml_citations.citations_unlinked cu ON cu.id = cl.citation_id
       JOIN moml.volumes v ON v.psmid = cu.moml_treatise
      WHERE cl.status LIKE 'linked%'
        AND cl.reporter_standard IS NOT NULL
      GROUP BY cl.reporter_standard, v.bibliographicid, 3,
               cl.cap_case_id, cl.er_case_id, cl.code_reporter_id, cl.stub_cite
 )
 SELECT l.reporter_standard,
        l.source,
        l.source || ':' || COALESCE(l.cap_case_id::text, l.er_case_id, l.code_reporter_id::text, l.stub_cite) AS case_key,
        l.cap_case_id,
        l.er_case_id,
        l.code_reporter_id,
        l.stub_cite,
        count(*) AS editions,
        sum(l.cites)::bigint AS cites
   FROM links l
   JOIN moml.treatises t ON t.bibliographicid = l.bibliographicid
  GROUP BY l.reporter_standard, l.source, l.cap_case_id, l.er_case_id, l.code_reporter_id, l.stub_cite
  WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS reporter_case_citations_uq
  ON moml_citations.reporter_case_citations USING btree (reporter_standard, case_key);
CREATE INDEX IF NOT EXISTS reporter_case_citations_editions_idx
  ON moml_citations.reporter_case_citations USING btree (reporter_standard, editions DESC);

COMMENT ON MATERIALIZED VIEW moml_citations.reporter_case_citations IS 'For each reporter and each case reached through a citation read as that reporter (citation_links.reporter_standard), the treatise editions and citations behind the link (issues #305 and #531). Refreshed by make db-maintenance.';

-- After this migration the seven materialized views are empty. Populate them
-- with `make db-maintenance`.

-- migrate:down
SET ROLE = law_admin;

-- The views as they were, reading the reporter from the whitelist row of the
-- spelling, and then the column.

DROP MATERIALIZED VIEW IF EXISTS moml_citations.reporter_case_citations;

CREATE MATERIALIZED VIEW IF NOT EXISTS moml_citations.reporter_case_citations AS
 WITH links AS (
     SELECT wl.reporter_standard,
            v.bibliographicid,
            CASE WHEN cl.cap_case_id IS NOT NULL THEN 'cap'
                 WHEN cl.er_case_id IS NOT NULL THEN 'er'
                 WHEN cl.code_reporter_id IS NOT NULL THEN 'code'
                 ELSE 'stub' END AS source,
            cl.cap_case_id,
            cl.er_case_id,
            cl.code_reporter_id,
            cl.stub_cite,
            count(*) AS cites
       FROM moml_citations.citation_links cl
       JOIN moml_citations.citations_unlinked cu ON cu.id = cl.citation_id
       JOIN legalhist.whitelist wl ON wl.reporter_found = cu.reporter_abbr AND wl.reporter_standard IS NOT NULL
       JOIN moml.volumes v ON v.psmid = cu.moml_treatise
      WHERE cl.status LIKE 'linked%'
      GROUP BY wl.reporter_standard, v.bibliographicid, 3,
               cl.cap_case_id, cl.er_case_id, cl.code_reporter_id, cl.stub_cite
 )
 SELECT l.reporter_standard,
        l.source,
        l.source || ':' || COALESCE(l.cap_case_id::text, l.er_case_id, l.code_reporter_id::text, l.stub_cite) AS case_key,
        l.cap_case_id,
        l.er_case_id,
        l.code_reporter_id,
        l.stub_cite,
        count(*) AS editions,
        sum(l.cites)::bigint AS cites
   FROM links l
   JOIN moml.treatises t ON t.bibliographicid = l.bibliographicid
  GROUP BY l.reporter_standard, l.source, l.cap_case_id, l.er_case_id, l.code_reporter_id, l.stub_cite
  WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS reporter_case_citations_uq
  ON moml_citations.reporter_case_citations USING btree (reporter_standard, case_key);
CREATE INDEX IF NOT EXISTS reporter_case_citations_editions_idx
  ON moml_citations.reporter_case_citations USING btree (reporter_standard, editions DESC);

COMMENT ON MATERIALIZED VIEW moml_citations.reporter_case_citations IS 'For each reporter standard and each case reached through a citation to it, the treatise editions and citations behind the link (issue #305). Refreshed by make db-maintenance.';

DROP MATERIALIZED VIEW IF EXISTS moml_citations.edition_reporter_citations;

CREATE MATERIALIZED VIEW IF NOT EXISTS moml_citations.edition_reporter_citations AS
 SELECT v.bibliographicid,
        wl.reporter_standard,
        count(*) AS cites,
        count(*) FILTER (WHERE cl.status LIKE 'linked%') AS linked
   FROM moml_citations.citations_unlinked cu
   JOIN legalhist.whitelist wl ON wl.reporter_found = cu.reporter_abbr AND wl.reporter_standard IS NOT NULL
   JOIN moml.volumes v ON v.psmid = cu.moml_treatise
   LEFT JOIN moml_citations.citation_links cl ON cl.citation_id = cu.id
  GROUP BY v.bibliographicid, wl.reporter_standard
  WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS edition_reporter_citations_uq
  ON moml_citations.edition_reporter_citations USING btree (bibliographicid, reporter_standard);
CREATE INDEX IF NOT EXISTS edition_reporter_citations_reporter_idx
  ON moml_citations.edition_reporter_citations USING btree (reporter_standard, cites DESC);

COMMENT ON MATERIALIZED VIEW moml_citations.edition_reporter_citations IS 'Citations from each MOML edition to each reporter standard, whitelisted and non-junk, with how many linked (issue #305). Refreshed by make db-maintenance.';

DROP MATERIALIZED VIEW IF EXISTS moml_citations.citations_unmatched_top;

CREATE MATERIALIZED VIEW IF NOT EXISTS moml_citations.citations_unmatched_top AS
 SELECT cu.volume,
        w.reporter_standard,
        cu.page,
        count(*) AS n
   FROM moml_citations.citations_unlinked cu
   LEFT JOIN moml_citations.citation_links cl ON cl.citation_id = cu.id
   JOIN legalhist.whitelist w ON w.reporter_found = cu.reporter_abbr AND w.junk = false
  WHERE cl.citation_id IS NULL OR cl.status = 'no_match'
  GROUP BY cu.volume, w.reporter_standard, cu.page
 HAVING count(*) >= 5
  ORDER BY count(*) DESC
  WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS citations_unmatched_top_uq
  ON moml_citations.citations_unmatched_top USING btree (volume, reporter_standard, page) NULLS NOT DISTINCT;
CREATE INDEX IF NOT EXISTS citations_unmatched_top_n_idx
  ON moml_citations.citations_unmatched_top USING btree (n DESC);
CREATE INDEX IF NOT EXISTS citations_unmatched_top_reporter_idx
  ON moml_citations.citations_unmatched_top USING btree (reporter_standard, n DESC);

DROP MATERIALIZED VIEW IF EXISTS opinion_citations.linking_dashboard_reporters;

CREATE MATERIALIZED VIEW IF NOT EXISTS opinion_citations.linking_dashboard_reporters AS
 SELECT wl.reporter_standard,
        count(*) FILTER (WHERE cl.status LIKE 'linked%') AS linked,
        count(*) FILTER (WHERE cl.status = 'no_match') AS no_match,
        count(*) FILTER (WHERE cl.status IS NULL) AS unprocessed,
        COALESCE(bool_or(r.jurisdiction LIKE 'uk:%'), false) AS uk
   FROM opinion_citations.citations_unlinked cu
   JOIN legalhist.whitelist wl ON cu.reporter_abbr = wl.reporter_found
   JOIN legalhist.reporters r ON r.reporter_standard = wl.reporter_standard
   LEFT JOIN opinion_citations.citation_links cl ON cl.citation_id = cu.id
  WHERE wl.reporter_standard IS NOT NULL
    AND wl.junk = false
    AND COALESCE(r.type, '') <> 'statute'
  GROUP BY wl.reporter_standard
  WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS linking_dashboard_reporters_uq
  ON opinion_citations.linking_dashboard_reporters USING btree (reporter_standard);

COMMENT ON MATERIALIZED VIEW opinion_citations.linking_dashboard_reporters IS 'Linked, no_match and unprocessed citations per reporter standard for the CAP corpus; the twin of moml_citations.linking_dashboard_reporters (issue #347). Refreshed by make db-maintenance.';

DROP MATERIALIZED VIEW IF EXISTS moml_citations.linking_dashboard_reporters;

CREATE MATERIALIZED VIEW IF NOT EXISTS moml_citations.linking_dashboard_reporters AS
 SELECT wl.reporter_standard,
        count(*) FILTER (WHERE cl.status LIKE 'linked%') AS linked,
        count(*) FILTER (WHERE cl.status = 'no_match') AS no_match,
        count(*) FILTER (WHERE cl.status IS NULL) AS unprocessed,
        COALESCE(bool_or(r.jurisdiction LIKE 'uk:%'), false) AS uk
   FROM moml_citations.citations_unlinked cu
   JOIN legalhist.whitelist wl ON cu.reporter_abbr = wl.reporter_found
   JOIN legalhist.reporters r ON r.reporter_standard = wl.reporter_standard
   LEFT JOIN moml_citations.citation_links cl ON cl.citation_id = cu.id
  WHERE wl.reporter_standard IS NOT NULL
    AND wl.junk = false
    AND COALESCE(r.type, '') <> 'statute'
  GROUP BY wl.reporter_standard
  WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS linking_dashboard_reporters_uq
  ON moml_citations.linking_dashboard_reporters USING btree (reporter_standard);

DROP VIEW IF EXISTS opinion_citations.linking_tier_summary;
DROP MATERIALIZED VIEW IF EXISTS opinion_citations.linking_dashboard_tiers;

CREATE MATERIALIZED VIEW IF NOT EXISTS opinion_citations.linking_dashboard_tiers AS
 SELECT wl.reporter_standard,
        cl.status,
        cl.match_tier,
        count(*) AS n
   FROM opinion_citations.citations_unlinked cu
   JOIN legalhist.whitelist wl ON cu.reporter_abbr = wl.reporter_found
   LEFT JOIN opinion_citations.citation_links cl ON cl.citation_id = cu.id
  WHERE wl.reporter_standard IS NOT NULL
    AND wl.junk = false
  GROUP BY wl.reporter_standard, cl.status, cl.match_tier
  WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS linking_dashboard_tiers_uq
  ON opinion_citations.linking_dashboard_tiers USING btree (reporter_standard, status, match_tier) NULLS NOT DISTINCT;

COMMENT ON MATERIALIZED VIEW opinion_citations.linking_dashboard_tiers IS 'Whitelisted, non-junk citations per reporter standard, status and match tier for the CAP corpus; the twin of moml_citations.linking_dashboard_tiers (issue #347). Refreshed by make db-maintenance.';

CREATE OR REPLACE VIEW opinion_citations.linking_tier_summary AS
 SELECT COALESCE(status, 'unprocessed') AS status,
        match_tier,
        sum(n) AS n,
        round(100.0 * sum(n) / sum(sum(n)) OVER (PARTITION BY status), 2) AS pct_of_status
   FROM opinion_citations.linking_dashboard_tiers
  GROUP BY status, match_tier
  ORDER BY sum(n) DESC;

COMMENT ON VIEW opinion_citations.linking_tier_summary IS 'Citations per status and match tier over the CAP corpus, with each tier''s share of its status; the twin of moml_citations.linking_tier_summary (issue #347).';

DROP VIEW IF EXISTS moml_citations.linking_tier_summary;
DROP MATERIALIZED VIEW IF EXISTS moml_citations.linking_dashboard_tiers;

CREATE MATERIALIZED VIEW IF NOT EXISTS moml_citations.linking_dashboard_tiers AS
 SELECT wl.reporter_standard,
        cl.status,
        cl.match_tier,
        count(*) AS n
   FROM moml_citations.citations_unlinked cu
   JOIN legalhist.whitelist wl ON cu.reporter_abbr = wl.reporter_found
   LEFT JOIN moml_citations.citation_links cl ON cl.citation_id = cu.id
  WHERE wl.reporter_standard IS NOT NULL
    AND wl.junk = false
  GROUP BY wl.reporter_standard, cl.status, cl.match_tier
  WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS linking_dashboard_tiers_uq
  ON moml_citations.linking_dashboard_tiers USING btree (reporter_standard, status, match_tier) NULLS NOT DISTINCT;

CREATE OR REPLACE VIEW moml_citations.linking_tier_summary AS
 SELECT COALESCE(status, 'unprocessed') AS status,
        match_tier,
        sum(n) AS n,
        round(100.0 * sum(n) / sum(sum(n)) OVER (PARTITION BY status), 2) AS pct_of_status
   FROM moml_citations.linking_dashboard_tiers
  GROUP BY status, match_tier
  ORDER BY sum(n) DESC;

DROP INDEX IF EXISTS opinion_citations.idx_citation_links_reporter;
DROP INDEX IF EXISTS moml_citations.idx_citation_links_reporter;
ALTER TABLE opinion_citations.citation_links DROP COLUMN IF EXISTS reporter_standard;
ALTER TABLE moml_citations.citation_links DROP COLUMN IF EXISTS reporter_standard;
