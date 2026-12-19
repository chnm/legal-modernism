-- Where cap.cases.first_page disagrees with the page of the case's own cite
-- (issue #462). Hopkins v. Hopkins is cited `10 Johns. 369` in cap.citations,
-- but its first_page is 375.
--
-- The linker is not misled by this: it links on the cite in cap.citations and
-- never on first_page, which it reads only to rank the cases that share one
-- cite by their length (last_page - first_page + 1, issue #359). Anything that
-- judges a pin cite by first_page is: a reader, or page-range matching.
--
-- A case is compared by its official cite, the page being the digits that end
-- it. Cases with no official cite, no first_page, or a cite that does not end
-- in a page are left out.
--
-- The first result is the whole of CAP by the decade decided; the second the
-- reporters decided before 1921 where the two disagree most.

WITH paged AS (
    SELECT c.id, c.reporter, c.decision_year, c.first_page,
           (regexp_match(ct.cite, '(\d+)$'))[1]::bigint AS cite_page
    FROM cap.cases c
    JOIN cap.citations ct ON ct."case" = c.id AND ct.type = 'official'
    WHERE c.first_page IS NOT NULL
      AND ct.cite ~ '\d+$'
)
SELECT (decision_year / 10) * 10                              AS decade,
       count(*)                                               AS cases,
       count(*) FILTER (WHERE first_page <> cite_page)        AS disagree,
       round(100.0 * count(*) FILTER (WHERE first_page <> cite_page) / count(*), 2) AS pct,
       count(*) FILTER (WHERE first_page > cite_page)         AS first_page_later,
       count(*) FILTER (WHERE first_page < cite_page)         AS first_page_earlier,
       percentile_disc(0.5) WITHIN GROUP (ORDER BY abs(first_page - cite_page))
           FILTER (WHERE first_page <> cite_page)             AS median_gap
FROM paged
GROUP BY 1
ORDER BY 1;

WITH paged AS (
    SELECT c.id, c.reporter, c.decision_year, c.first_page,
           (regexp_match(ct.cite, '(\d+)$'))[1]::bigint AS cite_page
    FROM cap.cases c
    JOIN cap.citations ct ON ct."case" = c.id AND ct.type = 'official'
    WHERE c.first_page IS NOT NULL
      AND ct.cite ~ '\d+$'
      AND c.decision_year <= 1920
)
SELECT r.short_name                                           AS reporter,
       min(p.decision_year) || '-' || max(p.decision_year)    AS years,
       count(*)                                               AS cases,
       count(*) FILTER (WHERE first_page <> cite_page)        AS disagree,
       round(100.0 * count(*) FILTER (WHERE first_page <> cite_page) / count(*), 1) AS pct,
       percentile_disc(0.5) WITHIN GROUP (ORDER BY abs(first_page - cite_page))
           FILTER (WHERE first_page <> cite_page)             AS median_gap
FROM paged p
JOIN cap.reporters r ON r.id = p.reporter
GROUP BY r.id, r.short_name
HAVING count(*) FILTER (WHERE first_page <> cite_page) >= 50
ORDER BY disagree DESC
LIMIT 40;
