-- How many citations a cite string must recur before it is treated as a case
-- (issue #248), and how often such a string is a case at all.
--
-- Since issue #533 the registry has no threshold: the linker makes a stub for
-- every citation of a reporter no source holds, and a reader counts a stub's
-- links to tell a case from a misprint. This query is how the threshold of
-- five the registry had until then was sized, and is still the evidence for
-- reading a stub cited five times or more as a case.
--
-- legalhist.stub_cases gives a record to cite strings in reporters no source
-- covers. Nothing checks those strings against a case list, because there is
-- none, so the threshold was sized from the reporters where a case list does
-- exist: on those, the linker then knew whether a heavily cited string was the
-- first page of a case or a pin cite into one (the cap_page_interior and
-- er_page_interior tiers, removed in issue #393; the calibration query is in
-- this file's history). Query 2 tests whether pin cites could be folded into
-- their case by page distance. Query 1 is the yield side of the trade.
--
-- Read-only; run with LAW_CLAUDE. Each query takes a few minutes over the full
-- citation_links table. Numbers quoted in the migration and on #248 are from
-- 2026-09-06.
SET statement_timeout = '30min';

-- 1. The pool and the yield at each threshold. Eligibility is the test
--    db/stub_cases.sql applied until issue #533: no real link and no miss
--    deeper than reporter_absent anywhere in the reporter. The reporter is the one each
--    citation was read as, citation_links.reporter_standard (issue #530).
WITH eligible AS (
  SELECT cl.reporter_standard
  FROM moml_citations.citation_links cl
  WHERE cl.status IN ('linked_cap', 'linked_code_reporter', 'linked_english_reports',
                      'linked_stub', 'no_match')
  GROUP BY cl.reporter_standard
  HAVING bool_and(cl.status = 'linked_stub'
                  OR (cl.status = 'no_match'
                      AND coalesce(cl.match_tier IN ('us_reporter_absent', 'uk_reporter_absent'), false)))
),
strings AS (
  SELECT cl.reporter_standard,
         CASE WHEN coalesce(r.single_vol, false) THEN coalesce(cu.volume, 1) ELSE cu.volume END AS volume,
         cu.page,
         count(*) AS n_citations,
         count(DISTINCT cu.moml_treatise) AS n_treatises
  FROM moml_citations.citation_links cl
  JOIN moml_citations.citations_unlinked cu ON cu.id = cl.citation_id
  JOIN legalhist.reporters r ON r.reporter_standard = cl.reporter_standard
  JOIN eligible e ON e.reporter_standard = cl.reporter_standard
  WHERE (cl.status = 'linked_stub'
         OR (cl.status = 'no_match' AND cl.match_tier IN ('us_reporter_absent', 'uk_reporter_absent')))
    AND cu.page > 0
  GROUP BY 1, 2, 3
  HAVING (CASE WHEN coalesce(r.single_vol, false) THEN coalesce(cu.volume, 1) ELSE cu.volume END) > 0
),
thresholds AS (SELECT unnest(ARRAY[1, 2, 3, 5, 10, 15, 20, 30, 50]) AS threshold)
SELECT t.threshold,
       count(*) FILTER (WHERE s.n_citations >= t.threshold)                       AS stubs,
       sum(s.n_citations) FILTER (WHERE s.n_citations >= t.threshold)             AS citations,
       round(100.0 * sum(s.n_citations) FILTER (WHERE s.n_citations >= t.threshold)
             / sum(s.n_citations), 1)                                            AS pct_of_pool,
       count(*) FILTER (WHERE s.n_treatises >= t.threshold)                       AS stubs_by_treatises
FROM thresholds t CROSS JOIN strings s
GROUP BY t.threshold
ORDER BY t.threshold;

-- 2. Could pin cites be folded into their case by distance? Among heavily cited
--    strings (>= 10) in the same covered volume, take each one with its nearest
--    heavily cited predecessor and ask whether they linked to the same case.
--    If proximity identified a pin cite, the share of same-case pairs at a gap
--    of one or two pages would be near 100%. It is not: cases in these
--    reporters are often shorter than the gap between two cited pages.
WITH hot AS (
  SELECT cl.reporter_standard, cu.volume, cu.page,
         min(coalesce(cl.cap_case_id::text, cl.er_case_id)) AS case_id,
         count(DISTINCT coalesce(cl.cap_case_id::text, cl.er_case_id)) AS cases
  FROM moml_citations.citation_links cl
  JOIN moml_citations.citations_unlinked cu ON cu.id = cl.citation_id
  WHERE cl.status IN ('linked_cap', 'linked_english_reports')
    AND cu.volume IS NOT NULL
  GROUP BY 1, 2, 3
  HAVING count(*) >= 10
),
pairs AS (
  SELECT page - lag(page) OVER w AS gap,
         case_id = lag(case_id) OVER w AS same_case
  FROM hot
  WHERE cases = 1
  WINDOW w AS (PARTITION BY reporter_standard, volume ORDER BY page)
)
SELECT CASE WHEN gap = 1 THEN '1' WHEN gap = 2 THEN '2' WHEN gap <= 5 THEN '3-5'
            WHEN gap <= 10 THEN '6-10' WHEN gap <= 20 THEN '11-20' ELSE '>20' END AS gap_pages,
       count(*)                                          AS pairs,
       round(100.0 * count(*) FILTER (WHERE same_case) / count(*), 1) AS pct_same_case
FROM pairs
WHERE gap IS NOT NULL
GROUP BY 1
ORDER BY min(gap);
