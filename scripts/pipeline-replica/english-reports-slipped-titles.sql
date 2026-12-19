-- The query that chose the Murrell entries to move (issue #460), kept so the
-- list in db/migrations/20261218180914_english-reports-slipped-titles.sql can
-- be checked or redone.
--
-- It writes tables to the schema `eval`, so it runs on the replica, never on
-- the real database, and on a copy of english_reports.cases as it was before
-- that migration (roll the migration back on the replica first):
--
--   psql "$REPLICA_URL" -X -q -f scripts/pipeline-replica/english-reports-slipped-titles.sql
--
-- eval.er_m1 is the entries that move to a record on the same page of the
-- reprint, eval.er_m2 the entries those pushed off a record that go on to a
-- record within two pages, and eval.er_plan every record changed, with the
-- entry it had and the one it gets. The migration's VALUES list is er_plan.
--
-- A title is tested against a record's er_name in two ways, either of which
-- passes it: one word of five letters or more from each party (w1, w2), or
-- every word of four letters or more in the title (tw). Generic words are
-- left out. An entry moves only when its own record's er_name has none of
-- the words, exactly one other record has them all, and each record is the
-- source or the target of one move.

CREATE SCHEMA IF NOT EXISTS eval;
DROP TABLE IF EXISTS eval.er_rec, eval.er_m1, eval.er_disp, eval.er_m2, eval.er_plan;
CREATE TABLE eval.er_rec AS
SELECT id, er_cite, split_part(er_cite, ' ', 1)::int AS ervol, split_part(er_cite, ' ', 3)::int AS erpage,
       er_parallel_cite, er_name, lower(coalesce(er_name,'')) AS lname,
       murrell_uid, murrell_year, murrell_title, word_count,
       CASE WHEN murrell_title LIKE '% v %' THEN
         (SELECT max(x) FROM regexp_split_to_table(lower(split_part(regexp_replace(murrell_title, '^(R|Rex|Regina|The King|The Queen) v ', ''), ' v ', 1)), '[^a-z]+') x WHERE length(x) >= 5 AND x NOT IN ('inhabitants','another','others','executor','executors','assignees','churchwardens','overseers','mayor','company','commissioners','justices','bishop','attorney','general','against','versus','parte','cases','demandant','tenant','vouchee','plaintiff','defendant','defendants','plaintiffs','administrator','administratrix','executrix','corporation','burgesses','commonalty','governor','sheriff','sheriffs','undersheriff','parish','hundred','county','london','widow','clerk','knight','baronet','esquire','infant','infants','bankrupt','bankrupts','trustees','guardians','wardens','dominus','regina','queen')) END AS w1,
       CASE WHEN murrell_title LIKE '% v %' THEN
         (SELECT max(x) FROM regexp_split_to_table(lower(split_part(murrell_title, ' v ', 2)), '[^a-z]+') x WHERE length(x) >= 5 AND x NOT IN ('inhabitants','another','others','executor','executors','assignees','churchwardens','overseers','mayor','company','commissioners','justices','bishop','attorney','general','against','versus','parte','cases','demandant','tenant','vouchee','plaintiff','defendant','defendants','plaintiffs','administrator','administratrix','executrix','corporation','burgesses','commonalty','governor','sheriff','sheriffs','undersheriff','parish','hundred','county','london','widow','clerk','knight','baronet','esquire','infant','infants','bankrupt','bankrupts','trustees','guardians','wardens','dominus','regina','queen')) END AS w2
,
       CASE WHEN murrell_title LIKE '% v %' THEN
         (SELECT array_agg(DISTINCT x) FROM regexp_split_to_table(lower(murrell_title), '[^a-z]+') x WHERE length(x) >= 4 AND x NOT IN ('inhabitants','another','others','executor','executors','assignees','churchwardens','overseers','mayor','company','commissioners','justices','bishop','attorney','general','against','versus','parte','cases','demandant','tenant','vouchee','plaintiff','defendant','defendants','plaintiffs','administrator','administratrix','executrix','corporation','burgesses','commonalty','governor','sheriff','sheriffs','undersheriff','parish','hundred','county','london','widow','clerk','knight','baronet','esquire','infant','infants','bankrupt','bankrupts','trustees','guardians','wardens','dominus','regina','queen','king','same','anon','anonymous','case','lord','lady','earl','duke','dame','rex')) END AS tw
FROM english_reports.cases;
CREATE INDEX ON eval.er_rec (er_cite);
CREATE INDEX ON eval.er_rec (ervol, erpage);

-- Step 1: the slip as #460 measured it, same page of the reprint.
CREATE TABLE eval.er_m1 AS
WITH cand AS (
  SELECT r.id AS src, s.id AS dst
  FROM eval.er_rec r JOIN eval.er_rec s ON s.er_cite = r.er_cite AND s.id <> r.id
  WHERE r.lname <> ''
    AND ((r.w1 IS NOT NULL AND r.w2 IS NOT NULL
          AND position(r.w1 IN r.lname) = 0 AND position(r.w2 IN r.lname) = 0
          AND position(r.w1 IN s.lname) > 0 AND position(r.w2 IN s.lname) > 0)
      OR (cardinality(r.tw) >= 2
          AND NOT EXISTS (SELECT 1 FROM unnest(r.tw) x WHERE position(x IN r.lname) > 0)
          AND NOT EXISTS (SELECT 1 FROM unnest(r.tw) x WHERE position(x IN s.lname) = 0)))
    AND r.er_name !~* '^(the )?same\M'
    AND s.murrell_title IS DISTINCT FROM r.murrell_title
)
SELECT * FROM cand c
WHERE (SELECT count(*) FROM cand x WHERE x.src = c.src) = 1
  AND (SELECT count(*) FROM cand x WHERE x.dst = c.dst) = 1;

-- Entries pushed off a record that receives one and whose own does not move.
CREATE TABLE eval.er_disp AS
SELECT s.* FROM eval.er_rec s
WHERE s.id IN (SELECT dst FROM eval.er_m1) AND s.id NOT IN (SELECT src FROM eval.er_m1)
  AND s.murrell_title IS NOT NULL;

-- Step 2: a home for a displaced entry: a record within two pages, left
-- without an entry by step 1 (or never having one), that carries its name.
CREATE TABLE eval.er_m2 AS
WITH free AS (
  SELECT r.* FROM eval.er_rec r
  WHERE r.id NOT IN (SELECT dst FROM eval.er_m1)
    AND (r.murrell_title IS NULL OR r.id IN (SELECT src FROM eval.er_m1))
),
cand AS (
  SELECT d.id AS src, f.id AS dst
  FROM eval.er_disp d JOIN free f ON f.ervol = d.ervol AND abs(f.erpage - d.erpage) <= 2 AND f.id <> d.id
  WHERE (d.w1 IS NOT NULL AND d.w2 IS NOT NULL AND position(d.w1 IN f.lname) > 0 AND position(d.w2 IN f.lname) > 0)
     OR (cardinality(d.tw) >= 2 AND NOT EXISTS (SELECT 1 FROM unnest(d.tw) x WHERE position(x IN f.lname) = 0))
     OR (d.murrell_title NOT LIKE '% v %' AND d.murrell_title !~* '^anon'
         AND (SELECT bool_and(position(x IN f.lname) > 0) AND count(*) > 0
              FROM regexp_split_to_table(lower(d.murrell_title), '[^a-z]+') x
              WHERE length(x) >= 5 AND x NOT IN ('inhabitants','another','others','executor','executors','assignees','churchwardens','overseers','mayor','company','commissioners','justices','bishop','attorney','general','against','versus','parte','cases','demandant','tenant','vouchee','plaintiff','defendant','defendants','plaintiffs','administrator','administratrix','executrix','corporation','burgesses','commonalty','governor','sheriff','sheriffs','undersheriff','parish','hundred','county','london','widow','clerk','knight','baronet','esquire','infant','infants','bankrupt','bankrupts','trustees','guardians','wardens','dominus','regina','queen')))
)
SELECT * FROM cand c
WHERE (SELECT count(*) FROM cand x WHERE x.src = c.src) = 1
  AND (SELECT count(*) FROM cand x WHERE x.dst = c.dst) = 1;

-- The plan: every record whose Murrell fields change, old and new.
CREATE TABLE eval.er_plan AS
WITH moves AS (SELECT * FROM eval.er_m1 UNION ALL SELECT * FROM eval.er_m2),
touched AS (SELECT src AS id FROM moves UNION SELECT dst FROM moves)
SELECT t.id, r.er_cite, r.er_parallel_cite, r.er_name,
       r.murrell_uid AS old_uid, r.murrell_year AS old_year, r.murrell_title AS old_title, r.word_count AS old_words,
       g.word_count AS new_words,
       g.murrell_uid AS new_uid,
       coalesce(g.murrell_year, r.murrell_year) AS new_year,
       g.murrell_title AS new_title,
       m.src AS from_id,
       CASE WHEN m.src IS NULL THEN 'vacated'
            WHEN r.murrell_title IS NULL THEN 'filled'
            WHEN t.id IN (SELECT src FROM moves) THEN 'replaced, own entry moved on'
            ELSE 'replaced, own entry dropped' END AS what
FROM touched t JOIN eval.er_rec r ON r.id = t.id
LEFT JOIN moves m ON m.dst = t.id
LEFT JOIN eval.er_rec g ON g.id = m.src;
