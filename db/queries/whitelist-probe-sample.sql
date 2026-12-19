-- The two inputs of TestWhitelistProbe (go/linker/whitelist_probe_test.go),
-- which reads a skipped reporter spelling from its own citations (issue #407).
-- Both are read-only and slow, a few minutes each, so each is written to a
-- file the probe then reads:
--
--   psql "$LAW_CLAUDE" -X -q -f db/queries/whitelist-probe-sample.sql
--
-- writes whitelist-probe-cites.tsv and whitelist-probe-baseline.tsv to the
-- working directory, which are LAW_PROBE_CITES and LAW_PROBE_BASELINE.

-- 1. The sample. Up to 40 citations, taken at random, of every spelling with
--    20 citations or more that the linker skipped as not whitelisted or as
--    junk, with what the probe needs to link each: the cite, the name printed
--    with it, and the year of the citing volume. n is the spelling's count.
\copy (WITH skipped AS (SELECT cu.reporter_abbr, cl.status, cu.volume, cu.page, cu.year, cu.case_name, cu.case_name_source, v.year AS source_year, cu.raw, count(*) OVER (PARTITION BY cu.reporter_abbr, cl.status) AS n, row_number() OVER (PARTITION BY cu.reporter_abbr, cl.status ORDER BY random()) AS k FROM moml_citations.citations_unlinked cu JOIN moml_citations.citation_links cl ON cl.citation_id = cu.id LEFT JOIN moml.volumes v ON v.psmid = cu.moml_treatise WHERE cl.status IN ('skipped_not_whitelisted', 'skipped_junk')) SELECT reporter_abbr, status, n, volume, page, year, case_name, case_name_source, source_year, raw FROM skipped WHERE n >= 20 AND k <= 40) TO 'whitelist-probe-cites.tsv'

-- 2. The baseline. How the citations of each reporter's listed spellings fare
--    now: how many there are, how many link to a source, and how many to a
--    stub cited five times or more in the two ledgers together, which is the
--    only kind of stub the probe counts (the linker makes a stub for every
--    citation of a reporter no source holds, issue #533). A spelling that is
--    the reporter should do about as well.
\copy (WITH often AS (SELECT stub_cite FROM (SELECT stub_cite FROM moml_citations.citation_links WHERE stub_cite IS NOT NULL UNION ALL SELECT stub_cite FROM opinion_citations.citation_links WHERE stub_cite IS NOT NULL) l GROUP BY 1 HAVING count(*) >= 5) SELECT w.reporter_standard, count(*), count(*) FILTER (WHERE cl.status IN ('linked_cap', 'linked_english_reports', 'linked_code_reporter')), count(*) FILTER (WHERE cl.status = 'linked_stub' AND cl.stub_cite IN (SELECT stub_cite FROM often)) FROM moml_citations.citations_unlinked cu JOIN moml_citations.citation_links cl ON cl.citation_id = cu.id JOIN legalhist.whitelist w ON w.reporter_found = cu.reporter_abbr WHERE NOT w.junk AND w.reporter_standard IS NOT NULL GROUP BY 1) TO 'whitelist-probe-baseline.tsv'
