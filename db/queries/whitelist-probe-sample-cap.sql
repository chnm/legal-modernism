-- The inputs of the whitelist probes for the CAP ledger (issue #522): the twin
-- of whitelist-probe-sample.sql, which draws them from the treatises. The
-- probes are TestWhitelistProbe (go/linker/whitelist_probe_test.go) and
-- TestStateReadingProbe (go/linker/state_reading_probe_test.go), and
-- scripts/build-cap-spellings-migration.py makes the migration from what they
-- write. Read-only; each query takes a minute or so and writes a file to the
-- working directory:
--
--   psql "$LAW_CLAUDE" -X -q -f db/queries/whitelist-probe-sample-cap.sql
--
-- Every line carries an eleventh field the treatises' sample has not: the
-- citing case's jurisdiction, as the us:xx code of legalhist.reporters.

-- 1. The skipped spellings, for TestWhitelistProbe (LAW_PROBE_CITES). Up to 40
--    citations, taken at random, of every spelling with 20 citations or more
--    that cite-linker-cap skipped as not whitelisted or as junk.
\copy (WITH skipped AS (SELECT cu.reporter_abbr, cl.status, cu.volume, cu.page, cu.year, cu.case_name, cu.case_name_source, c.decision_year AS source_year, cu.raw, coalesce(jc.jurisdiction, '') AS jurisdiction, count(*) OVER (PARTITION BY cu.reporter_abbr, cl.status) AS n, row_number() OVER (PARTITION BY cu.reporter_abbr, cl.status ORDER BY random()) AS k FROM opinion_citations.citations_unlinked cu JOIN opinion_citations.citation_links cl ON cl.citation_id = cu.id JOIN cap.cases c ON c.id = cu.cap_case LEFT JOIN legalhist.cap_jurisdiction_codes jc ON jc.cap_jurisdiction = c.jurisdiction WHERE cl.status IN ('skipped_not_whitelisted', 'skipped_junk')) SELECT reporter_abbr, status, n, volume, page, year, case_name, case_name_source, source_year, raw, jurisdiction FROM skipped WHERE n >= 20 AND k <= 40) TO 'whitelist-probe-cap-cites.tsv'

-- 2. The baseline (LAW_PROBE_BASELINE): how the citations of each reporter's
--    listed spellings fare now in the CAP ledger. A stub counts when it is
--    cited five times or more in the two ledgers together, as in
--    whitelist-probe-sample.sql.
\copy (WITH often AS (SELECT stub_cite FROM (SELECT stub_cite FROM moml_citations.citation_links WHERE stub_cite IS NOT NULL UNION ALL SELECT stub_cite FROM opinion_citations.citation_links WHERE stub_cite IS NOT NULL) l GROUP BY 1 HAVING count(*) >= 5) SELECT w.reporter_standard, count(*), count(*) FILTER (WHERE cl.status IN ('linked_cap', 'linked_english_reports', 'linked_code_reporter')), count(*) FILTER (WHERE cl.status = 'linked_stub' AND cl.stub_cite IN (SELECT stub_cite FROM often)) FROM opinion_citations.citations_unlinked cu JOIN opinion_citations.citation_links cl ON cl.citation_id = cu.id JOIN legalhist.whitelist w ON w.reporter_found = cu.reporter_abbr WHERE NOT w.junk AND w.reporter_standard IS NOT NULL GROUP BY 1) TO 'whitelist-probe-cap-baseline.tsv'

-- 3. The listed spellings that miss in one state, for TestStateReadingProbe
--    (LAW_PROBE_CITES). A spelling the whitelist reads as one reporter can be
--    another in the opinions of one state: "How." is Howard's U.S. Reports,
--    and in a New York opinion Howard's Practice Reports. For every spelling
--    and citing jurisdiction with 100 misses or more, and under half of its
--    citations linked, up to 40 of the misses at random. n is the number of
--    misses, and status is no_match.
\copy (WITH tallied AS (SELECT cu.reporter_abbr, coalesce(jc.jurisdiction, '') AS jurisdiction, cl.status, cu.volume, cu.page, cu.year, cu.case_name, cu.case_name_source, c.decision_year AS source_year, cu.raw, count(*) FILTER (WHERE cl.status = 'no_match') OVER w AS misses, count(*) FILTER (WHERE cl.status LIKE 'linked%') OVER w AS linked, row_number() OVER (PARTITION BY cu.reporter_abbr, jc.jurisdiction, cl.status ORDER BY random()) AS k FROM opinion_citations.citations_unlinked cu JOIN opinion_citations.citation_links cl ON cl.citation_id = cu.id JOIN cap.cases c ON c.id = cu.cap_case JOIN legalhist.cap_jurisdiction_codes jc ON jc.cap_jurisdiction = c.jurisdiction WHERE cl.status = 'no_match' OR cl.status LIKE 'linked%' WINDOW w AS (PARTITION BY cu.reporter_abbr, jc.jurisdiction)) SELECT reporter_abbr, status, misses, volume, page, year, case_name, case_name_source, source_year, raw, jurisdiction FROM tallied WHERE status = 'no_match' AND misses >= 100 AND linked < misses AND k <= 40) TO 'whitelist-probe-cap-state-cites.tsv'
