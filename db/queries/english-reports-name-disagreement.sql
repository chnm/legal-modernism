-- English Reports records whose two names disagree (issue #460).
--
-- english_reports.cases carries two names: er_name, the title as the reprint
-- prints it, and murrell_title, the short title of Murrell's index. For most
-- records they are the same case. Where several short cases share one page of
-- the English Reports, Murrell's entries had been joined to the wrong record:
-- `3 Salk 285` was "Brown versus Burlace" in er_name and "Ruth v Weddall" in
-- murrell_title, and the record beside it was "Ruth versus Weddall" with no
-- Murrell title.
--
-- db/migrations/20261218180914_english-reports-slipped-titles.sql moved 834
-- of those entries to the record that carries the name, and
-- english_reports.murrell_title_moves records each. This query is how they
-- were first counted (701, before that migration), and what it lists now is
-- what the migration left: records headed "Same v. ...", whose Murrell title
-- may be their own; an entry more than one record could take; and a title
-- that names a neighbour which already carries the same title.
--
-- The linker's name check (issue #323) reads both names and accepts either,
-- so a record of this kind still passes for the right case, and also for a
-- neighbour's name. Anything that shows or searches one name alone is misled.
--
-- The test is rough: a record disagrees when neither party of murrell_title
-- (its last word in alphabetical order of five letters or more) occurs in
-- er_name. A party spelled differently in the two (Legh, Leigh) counts as a
-- disagreement, so the first count is an upper bound; `sibling_has_the_name`,
-- where another record on the same page of the reprint carries both parties,
-- is the slip itself.
--
-- The first result counts them; the second lists the slipped records with the
-- neighbour that has the name.

WITH named AS (
    SELECT id, er_cite, er_parallel_cite, er_name, murrell_title,
           lower(split_part(regexp_replace(murrell_title, '^(R|Rex|Regina|The King|The Queen) v ', ''), ' v ', 1)) AS p1,
           lower(split_part(murrell_title, ' v ', 2)) AS p2
    FROM english_reports.cases
    WHERE murrell_title LIKE '% v %' AND coalesce(er_name, '') <> ''
),
words AS (
    SELECT n.*,
           (SELECT max(x) FROM regexp_split_to_table(p1, '[^a-z]+') x WHERE length(x) >= 5) AS w1,
           (SELECT max(x) FROM regexp_split_to_table(p2, '[^a-z]+') x WHERE length(x) >= 5) AS w2
    FROM named n
),
judged AS (
    SELECT w.*,
           position(w1 IN lower(er_name)) > 0 AS m1,
           position(w2 IN lower(er_name)) > 0 AS m2
    FROM words w
    WHERE w1 IS NOT NULL AND w2 IS NOT NULL
)
SELECT count(*)                                       AS records_compared,
       count(*) FILTER (WHERE NOT m1 AND NOT m2)      AS neither_party_in_er_name,
       count(*) FILTER (WHERE NOT m1 AND NOT m2
                          AND er_name ~* '^(the )?same|anonymous|term|^cases ') AS placeholder_er_name,
       count(*) FILTER (WHERE NOT m1 AND NOT m2 AND EXISTS (
           SELECT 1 FROM english_reports.cases s
           WHERE s.er_cite = j.er_cite AND s.id <> j.id
             AND position(j.w1 IN lower(s.er_name)) > 0
             AND position(j.w2 IN lower(s.er_name)) > 0)) AS sibling_has_the_name
FROM judged j;

WITH named AS (
    SELECT id, er_cite, er_parallel_cite, er_name, murrell_title,
           lower(split_part(regexp_replace(murrell_title, '^(R|Rex|Regina|The King|The Queen) v ', ''), ' v ', 1)) AS p1,
           lower(split_part(murrell_title, ' v ', 2)) AS p2
    FROM english_reports.cases
    WHERE murrell_title LIKE '% v %' AND coalesce(er_name, '') <> ''
),
words AS (
    SELECT n.*,
           (SELECT max(x) FROM regexp_split_to_table(p1, '[^a-z]+') x WHERE length(x) >= 5) AS w1,
           (SELECT max(x) FROM regexp_split_to_table(p2, '[^a-z]+') x WHERE length(x) >= 5) AS w2
    FROM named n
)
SELECT w.id, w.er_cite, w.er_parallel_cite, w.er_name, w.murrell_title,
       s.id AS sibling_id, s.er_parallel_cite AS sibling_cite, s.er_name AS sibling_er_name
FROM words w
JOIN english_reports.cases s
  ON s.er_cite = w.er_cite AND s.id <> w.id
 AND position(w.w1 IN lower(s.er_name)) > 0
 AND position(w.w2 IN lower(s.er_name)) > 0
WHERE w.w1 IS NOT NULL AND w.w2 IS NOT NULL
  AND position(w.w1 IN lower(w.er_name)) = 0
  AND position(w.w2 IN lower(w.er_name)) = 0
ORDER BY w.er_cite, w.id;
