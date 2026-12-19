-- migrate:up
SET ROLE = law_admin;

-- Settle the doubtful work groupings (issue #336).
--
-- The works migration (20260925170000_moml-works.sql, issue #335) left apart
-- any pair of editions it was unsure of, and issue #336 listed those pairs for
-- a second look. The review gave two rules.
--
-- Be generous. A work is the one way to see "Pomeroy on equity" whole, and the
-- edition remains for anyone who wants the finer distinction, so the same
-- author on the same subject is one work. Each row of work_joins below says
-- that the work of the edition on the left joins the work of the edition on
-- the right, taking all its editions with it:
--
--   * a later edition under a new title (Bishop's New commentaries on marriage,
--     Pierce's Law of railroads, Herman's Estoppel and res judicata, Burke's
--     Works and correspondence);
--   * a book on a narrower subject that continues the edition numbering of the
--     work it came out of (Wharton's Criminal evidence and Criminal pleading
--     out of his Criminal law; Woolrych's Law of sewers, styled the second
--     edition of his Waters and sewers);
--   * a companion with its own edition numbering, marked derivative: Tidd's
--     Forms beside his Practice, Daniell's Chancery forms beside his Chancery
--     practice;
--   * a casebook by the author of a treatise on the same subject, marked
--     derivative, though it does not say that it accompanies it (Fetter,
--     Wambaugh, Burdick);
--   * the second, third and fourth parts of Coke's Institutes, which were three
--     works and are one;
--   * a work that split in two, with both the books it became: Fraser's
--     Personal and domestic relations with his Husband and wife, his Parent and
--     child and his Master and servant; Oke's Game and fishery laws with the
--     Game laws and the Fishery laws; Bays's Agency and partnership with his
--     Agency and his Partnerships.
--
-- A gloss is the exception. A book that presents itself as a separate work on
-- another author's text is not joined to that text's work: it is a work of its
-- own, and moml.works.gloss marks it. Nine works are glosses:
--
--   * made from two works at once: Indermaur's epitome (of Tudor, and of White
--     and Tudor), Higgins's analysis (of Leake and of Benjamin), Keener's
--     selections (from Leake and from Finch), Pratt's Laws relating to the poor
--     (a supplement to Bott and to Nolan);
--   * "founded on" another's treatise: Griffith on bankruptcy (Archbold), Black
--     on the removal of causes (Dillon);
--   * Coke upon Littleton, the first part of the Institutes, which is a
--     commentary on Littleton's Tenures and stays apart from the other three
--     parts;
--   * two that the works migration had joined to the text they gloss, and that
--     come back out here as works of their own: Folkard's Law of slander and
--     libel, "founded upon the treatise of the late Mr. Starkie", out of
--     Starkie's work, and Huffcut's American cases on contract, "arranged in
--     accordance with the analysis of Anson on contract", out of Anson's.
--     Huffcut's casebooks were derivative editions of Anson, and are the
--     editions of their own work now.
--
-- A derivative (an abridgment, an analysis, a question book, a supplement) is
-- still an edition of the work it was made from, marked editions.derivative;
-- the review left those joined. So are Halleck's Elements of international law,
-- Pomeroy's Equitable remedies and Beale's Shorter selection, each made by the
-- author of the work it is joined to. Lewis and Nichols on eminent domain, two
-- authors whom Gale catalogued as one volume set, stay apart.
--
-- 37 editions in 21 works move, and the 21 works they leave are deleted, since
-- every work has an edition; ten editions leave two works for two new ones.
-- The works joined to keep their ids, and their principal edition (the
-- earliest that is not derivative) has the author it had. Two of them are
-- renamed, because the title of one book no longer says what the work holds:
-- Coke's, which was "The second part of the Institutes of the laws of England",
-- and Fraser's, whose title had been cut at its first colon to "A treatise on
-- the law of Scotland". Work ids are not renumbered, so they now have gaps.
--
-- moml_citations.edition_citation_counts and work_citation_counts carry the
-- work id, so run make db-maintenance afterwards.

-- 1. The flag.
ALTER TABLE moml.works
  ADD COLUMN IF NOT EXISTS gloss boolean NOT NULL DEFAULT false;

COMMENT ON COLUMN moml.works.gloss IS
  'True when the work is a gloss: a book that presents itself as a separate work on another author''s text (founded on it, a commentary on it, an analysis of it or selections from it). A gloss is a work of its own, never an edition or a derivative of the work it glosses.';
COMMENT ON COLUMN moml.works.title IS
  'Main title of the work''s principal edition, or a title given by hand to a work that joins books with different titles.';

-- 2. The glosses that come out of the work they gloss. Each row is an edition
-- that leaves the work of glossed_bibliographicid for a new work, named as
-- given, which is the main title and first author of its earliest edition.
CREATE TEMPORARY TABLE gloss_splits (
  bibliographicid text PRIMARY KEY,
  glossed_bibliographicid text NOT NULL,
  author text NOT NULL,
  title text NOT NULL
) ON COMMIT DROP;

INSERT INTO gloss_splits (bibliographicid, glossed_bibliographicid, author, title)
VALUES
  -- Folkard's editions of 1876 to 1908, and Wood's American edition of 1877.
  ('ocm32145276',  'ocm32048420', 'Folkard, Henry Coleman', 'The law of slander and libel'),
  ('ocm17783531',  'ocm32048420', 'Folkard, Henry Coleman', 'The law of slander and libel'),
  ('ocm32040989',  'ocm32048420', 'Folkard, Henry Coleman', 'The law of slander and libel'),
  ('ocm17783527',  'ocm32048420', 'Folkard, Henry Coleman', 'The law of slander and libel'),
  ('CTRG95-B4674', 'ocm32048420', 'Folkard, Henry Coleman', 'The law of slander and libel'),
  -- Huffcut's casebook, 1894 to 1925; from its third edition, Selected cases
  -- on the law of contracts.
  ('ocm22272281',  'ocm18430360', 'Huffcut, Ernest W. (Ernest Wilson)', 'American cases on contract'),
  ('CTRG95-B3921', 'ocm18430360', 'Huffcut, Ernest W. (Ernest Wilson)', 'American cases on contract'),
  ('ocm22272272',  'ocm18430360', 'Huffcut, Ernest W. (Ernest Wilson)', 'American cases on contract'),
  ('CTRG95-B2138', 'ocm18430360', 'Huffcut, Ernest W. (Ernest Wilson)', 'American cases on contract'),
  ('CTRG99-B485',  'ocm18430360', 'Huffcut, Ernest W. (Ernest Wilson)', 'American cases on contract');

DO $$
DECLARE
  s record;
  n bigint;
  new_id integer;
BEGIN
  SELECT count(*) INTO n FROM gloss_splits g JOIN moml.editions e USING (bibliographicid);
  IF n <> 10 THEN
    RAISE EXCEPTION 'found % of the 10 editions to split out', n;
  END IF;

  FOR s IN
    SELECT g.glossed_bibliographicid, g.author, g.title,
           array_agg(g.bibliographicid) AS editions,
           t.work_id AS glossed_work,
           count(*) FILTER (WHERE e.work_id = t.work_id) AS still_joined
    FROM gloss_splits g
    JOIN moml.editions e USING (bibliographicid)
    JOIN moml.editions t ON t.bibliographicid = g.glossed_bibliographicid
    GROUP BY g.glossed_bibliographicid, g.author, g.title, t.work_id
    ORDER BY g.title
  LOOP
    -- Editions that have already left the work have been split out, and stay.
    CONTINUE WHEN s.still_joined = 0;
    IF s.still_joined <> cardinality(s.editions) THEN
      RAISE EXCEPTION 'only % of the % editions of "%" are in work %',
        s.still_joined, cardinality(s.editions), s.title, s.glossed_work;
    END IF;
    INSERT INTO moml.works (work_id, author, title, gloss)
    VALUES ((SELECT max(work_id) + 1 FROM moml.works), s.author, s.title, true)
    RETURNING work_id INTO new_id;
    UPDATE moml.editions
    SET work_id = new_id,
        derivative = false
    WHERE bibliographicid = ANY (s.editions);
  END LOOP;
END $$;

SELECT setval(pg_get_serial_sequence('moml.works', 'work_id'), (SELECT max(work_id) FROM moml.works));

-- 3. The works that join another.
CREATE TEMPORARY TABLE work_joins (
  source_bibliographicid text PRIMARY KEY,
  target_bibliographicid text NOT NULL,
  derivative boolean NOT NULL,
  note text NOT NULL
) ON COMMIT DROP;

INSERT INTO work_joins (source_bibliographicid, target_bibliographicid, derivative, note)
VALUES
  ('ocm13275645',  'ocm13509560',  false, 'Bishop, New commentaries on marriage, divorce, and separation (1891): his Commentaries on marriage and divorce, retitled'),
  ('ocm17794831',  'ocm17794826',  false, 'Pierce, Law of railroads (1881): his American railroad law, retitled'),
  ('ocm13357455',  'ocm33240647',  false, 'Herman, Estoppel and res judicata (1886): his Law of estoppel, retitled'),
  ('ocm13832305',  'ocm13831928',  false, 'Burke, Works and correspondence (1852): his Works'),
  ('ocm32009859',  'ocm21010963',  false, 'Wharton, Evidence in criminal issues: continues the edition numbering of his Criminal law'),
  ('ocm31476692',  'ocm21010963',  false, 'Wharton, Criminal pleading and practice: continues the edition numbering of his Criminal law'),
  ('ocm32082697',  'ocm23045004',  false, 'Woolrych, Law of sewers: styled the second edition of his Waters and sewers'),
  ('ocm28759717',  'ocm28759718',  true,  'Tidd, Forms of practical proceedings: the companion to his Practice'),
  ('ocm32846880',  'ocm29628720',  true,  'Daniell''s Chancery forms: the companion to his Chancery practice'),
  ('ocm23367633',  'ocm23367631',  true,  'Fetter, Illustrative cases upon equity jurisprudence: casebook beside his Handbook'),
  ('ocm12779989',  'ocm12779428',  true,  'Wambaugh, Cases for analysis: casebook beside his Study of cases'),
  ('ocm17348482',  'ocm17348477',  true,  'Burdick, Selected cases on the law of partnership: casebook beside his Law of partnership'),
  ('ocm13735920',  'ocm14442790',  false, 'Coke, third part of the Institutes: one work with the second and fourth parts'),
  ('ocm13735883',  'ocm14442790',  false, 'Coke, fourth part of the Institutes: one work with the second and third parts'),
  ('ocm31898495',  'ocm31898548',  false, 'Fraser, Parent and child and guardian and ward: half of his Personal and domestic relations (1846)'),
  ('ocm17011457',  'ocm31898548',  false, 'Fraser, Husband and wife: half of his Personal and domestic relations (1846)'),
  ('ocm20369504',  'ocm31898548',  false, 'Fraser, Master and servant: with his Personal and domestic relations'),
  ('ocm22634378',  'ocm22634418',  false, 'Oke''s Game laws: half of his Handy book of the game and fishery laws (1863)'),
  ('CTRG98-B1506', 'ocm22634418',  false, 'Oke, Handy book of the fishery laws: half of his Handy book of the game and fishery laws (1863)'),
  ('CTRG98-B662',  'CTRG95-B3240', false, 'Bays, Law of agency (1921): half of his Agency and partnership (1912)'),
  ('CTRG98-B661',  'CTRG95-B3240', false, 'Bays, Law of partnerships (1921): half of his Agency and partnership (1912)');

-- The work each edition is in now. A row whose two editions already share a
-- work has been applied, and moves nothing.
CREATE TEMPORARY TABLE work_moves ON COMMIT DROP AS
SELECT j.source_bibliographicid, j.derivative,
       s.work_id AS from_work, t.work_id AS to_work
FROM work_joins j
JOIN moml.editions s ON s.bibliographicid = j.source_bibliographicid
JOIN moml.editions t ON t.bibliographicid = j.target_bibliographicid;

DO $$
DECLARE
  n bigint;
BEGIN
  SELECT count(*) INTO n FROM work_moves;
  IF n <> 21 THEN
    RAISE EXCEPTION 'found the editions of % of the 21 joins', n;
  END IF;
  -- No work is both moved and moved into, so one pass is enough.
  SELECT count(*) INTO n FROM work_moves a JOIN work_moves b ON a.to_work = b.from_work
  WHERE b.from_work <> b.to_work;
  IF n <> 0 THEN
    RAISE EXCEPTION '% joins target a work that is itself being moved', n;
  END IF;
END $$;

UPDATE moml.editions e
SET work_id = m.to_work,
    derivative = e.derivative OR m.derivative
FROM work_moves m
WHERE e.work_id = m.from_work
  AND m.from_work <> m.to_work;

DELETE FROM moml.works w
USING work_moves m
WHERE w.work_id = m.from_work
  AND m.from_work <> m.to_work;

-- 4. The glosses, each named by one of its editions.
UPDATE moml.works w
SET gloss = true
WHERE NOT w.gloss
  AND w.work_id IN (
    SELECT e.work_id FROM moml.editions e
    WHERE e.bibliographicid IN (
      'ocm20369515',   -- Indermaur, Epitome of leading conveyancing and equity cases
      'ocm18423373',   -- Higgins, Analysis of Leake on contracts and Benjamin on sales
      'ocm32451317',   -- Keener, Selections from Leake and Finch
      'ocm23040662',   -- Pratt, Laws relating to the poor
      'ocm21290152',   -- Griffith, Law and practice in bankruptcy
      'ocm22610977',   -- Black, Removal of causes
      'ocm12701551',   -- Coke upon Littleton
      'ocm32145276',   -- Folkard, Law of slander and libel
      'ocm22272281')); -- Huffcut, American cases on contract

-- 5. The two works whose title no longer says what they hold.
UPDATE moml.works w
SET title = x.title
FROM (VALUES
  ('ocm14442790', 'The second, third and fourth parts of the Institutes of the laws of England'),
  ('ocm31898548', 'A treatise on the law of Scotland as applicable to the personal and domestic relations')
) AS x (bibliographicid, title)
JOIN moml.editions e USING (bibliographicid)
WHERE w.work_id = e.work_id
  AND w.title <> x.title;

-- Checks.
DO $$
DECLARE
  n bigint;
  r record;
BEGIN
  SELECT count(*) INTO n FROM moml.works w
  WHERE NOT EXISTS (SELECT 1 FROM moml.editions e WHERE e.work_id = w.work_id);
  IF n <> 0 THEN
    RAISE EXCEPTION '% works have no edition', n;
  END IF;

  -- The size of each work that was joined to or divided, by one of its editions.
  FOR r IN
    SELECT x.bibliographicid, x.expected,
           (SELECT count(*) FROM moml.editions e
             WHERE e.work_id = (SELECT work_id FROM moml.editions WHERE bibliographicid = x.bibliographicid)) AS found
    FROM (VALUES ('ocm13509560', 7),    -- Bishop on marriage and divorce
                 ('ocm17794826', 3),    -- Pierce on railroads
                 ('ocm33240647', 2),    -- Herman on estoppel
                 ('ocm13831928', 3),    -- Burke's Works
                 ('ocm21010963', 16),   -- Wharton's Criminal law
                 ('ocm23045004', 5),    -- Woolrych on waters and sewers
                 ('ocm28759718', 19),   -- Tidd's Practice
                 ('ocm29628720', 18),   -- Daniell's Chancery practice
                 ('ocm23367631', 2),    -- Fetter on equity
                 ('ocm12779428', 4),    -- Wambaugh's Study of cases
                 ('ocm17348477', 5),    -- Burdick on partnership
                 ('ocm14442790', 5),    -- Coke's Institutes, parts 2 to 4
                 ('ocm31898548', 6),    -- Fraser on the domestic relations
                 ('ocm22634418', 5),    -- Oke on the game and fishery laws
                 ('CTRG95-B3240', 3),   -- Bays on agency and partnership
                 ('ocm32048420', 5),    -- Starkie on slander, without Folkard
                 ('ocm32145276', 5),    -- Folkard on slander and libel
                 ('ocm18430360', 23),   -- Anson on contract, without Huffcut
                 ('ocm22272281', 5))    -- Huffcut's cases on contract
         AS x (bibliographicid, expected)
  LOOP
    IF r.found IS DISTINCT FROM r.expected THEN
      RAISE EXCEPTION 'the work of % has % editions, expected %', r.bibliographicid, r.found, r.expected;
    END IF;
  END LOOP;

  SELECT count(*) INTO n FROM moml.works WHERE gloss;
  IF n <> 9 THEN
    RAISE EXCEPTION '% works are glosses, expected 9', n;
  END IF;

  -- A gloss is not in the work it glosses.
  SELECT count(*) INTO n
  FROM gloss_splits g
  JOIN moml.editions e USING (bibliographicid)
  JOIN moml.editions t ON t.bibliographicid = g.glossed_bibliographicid
  WHERE e.work_id = t.work_id;
  IF n <> 0 THEN
    RAISE EXCEPTION '% glosses are still in the work they gloss', n;
  END IF;

  -- Each work joined to, and each gloss, carries the first author of its
  -- principal edition: none of the editions that joined is an earlier one, not
  -- derivative, by somebody else.
  SELECT count(*) INTO n
  FROM moml.works w
  JOIN LATERAL (
    SELECT btrim(regexp_replace(split_part(coalesce(e.author, ''), ';', 1), '\s+', ' ', 'g')) AS first_author
    FROM moml.editions e
    JOIN moml.volumes v USING (bibliographicid)
    WHERE e.work_id = w.work_id AND NOT e.derivative
    GROUP BY e.bibliographicid, e.author
    ORDER BY min(v.year), e.bibliographicid
    LIMIT 1
  ) p ON true
  WHERE (w.gloss OR w.work_id IN (SELECT to_work FROM work_moves))
    AND p.first_author IS DISTINCT FROM coalesce(w.author, '');
  IF n <> 0 THEN
    RAISE EXCEPTION '% works are not named for the author of their principal edition', n;
  END IF;
END $$;

ANALYZE moml.works, moml.editions;

-- migrate:down
SET ROLE = law_admin;

-- The 21 works that were joined to another, as they were, and the editions
-- that were in them.
INSERT INTO moml.works (work_id, author, title)
VALUES
  (152,   'Tidd, William', 'Appendix to the Practice of the Court of King''s Bench in personal actions, &c.'),
  (327,   'Coke, Edward, Sir', 'The third part of the institutes of the laws of England'),
  (672,   'Coke, Edward, Sir', 'The fourth part of the Institutes of the laws of England'),
  (3221,  'Woolrych, Humphry W. (Humphry William)', 'A treatise of the law of sewers'),
  (3467,  'Burke, Edmund', 'The works and correspondence of the Right Honourable Edmund Burke'),
  (5004,  'Fraser, Patrick Fraser, Lord', 'A treatise on the law of Scotland relative to parent and child and guardian and ward'),
  (5690,  'Fraser, Patrick Fraser, Lord', 'Treatise on the law of Scotland relative to master and servant, and master and apprentice'),
  (6171,  'Fraser, Patrick Fraser, Lord', 'Treatise on husband and wife according to the law of Scotland'),
  (6400,  'Willis Bund, J. W. (John William)', 'Oke''s Handy book of the game laws'),
  (6675,  'Upjohn, William Henry', 'Daniell''s Chancery forms'),
  (6845,  'Wharton, Francis', 'A treatise on criminal pleading and practice'),
  (6846,  'Wharton, Francis', 'A treatise on the law of evidence in criminal issues'),
  (6964,  'Pierce, Edward Lillie', 'A treatise on the law of railroads'),
  (7849,  'Herman, Henry M. (Henry Morrison)', 'Commentaries on the law of estoppel and res judicata'),
  (8729,  'Bishop, Joel Prentiss', 'New commentaries on marriage, divorce, and separation'),
  (9442,  'Wambaugh, Eugene', 'Cases for analysis'),
  (9549,  'Fetter, Norman', 'Illustrative cases upon equity jurisprudence'),
  (10168, 'Burdick, Francis M', 'Selected cases on the law of partnership'),
  (11221, 'Oke, George Colwell', 'A handy book of the fishery laws'),
  (15155, 'Bays, Alfred W. (Alfred William)', 'Law of agency'),
  (15156, 'Bays, Alfred W. (Alfred William)', 'The law of partnerships')
ON CONFLICT (work_id) DO NOTHING;

UPDATE moml.editions e
SET work_id = o.work_id,
    derivative = o.derivative
FROM (VALUES
  ('ocm28759717',  152,   false),
  ('ocm28759724',  152,   false),
  ('ocm30409272',  152,   false),
  ('ocm30820555',  152,   false),
  ('ocm31813978',  152,   true),
  ('ocm13735904',  327,   false),
  ('ocm13735920',  327,   false),
  ('ocm13735883',  672,   false),
  ('ocm32082697',  3221,  false),
  ('ocm32812938',  3221,  false),
  ('ocm13832305',  3467,  false),
  ('CTRG95-B3669', 5004,  false),
  ('ocm31898495',  5004,  false),
  ('ocm20369504',  5690,  false),
  ('ocm20369664',  5690,  false),
  ('ocm17011457',  6171,  false),
  ('CTRG98-B2411', 6400,  false),
  ('ocm22634378',  6400,  false),
  ('ocm22634400',  6400,  false),
  ('CTRG97-B435',  6675,  false),
  ('CTRG97-B577',  6675,  false),
  ('ocm32846880',  6675,  false),
  ('ocm32847066',  6675,  false),
  ('ocm31476692',  6845,  false),
  ('ocm31476841',  6845,  false),
  ('CTRG97-B967',  6846,  false),
  ('ocm32009859',  6846,  false),
  ('ocm32009945',  6846,  false),
  ('ocm17794831',  6964,  false),
  ('ocm13357455',  7849,  false),
  ('ocm13275645',  8729,  false),
  ('ocm12779989',  9442,  false),
  ('ocm23367633',  9549,  false),
  ('ocm17348482',  10168, false),
  ('CTRG98-B1506', 11221, false),
  ('CTRG98-B662',  15155, false),
  ('CTRG98-B661',  15156, false)
) AS o (bibliographicid, work_id, derivative)
WHERE e.bibliographicid = o.bibliographicid;

-- Folkard's editions go back into Starkie's work, and Huffcut's casebooks into
-- Anson's as derivative editions. The two works they leave are deleted.
UPDATE moml.editions e
SET work_id = t.work_id,
    derivative = o.derivative
FROM (VALUES
  ('ocm32145276',  'ocm32048420', false),
  ('ocm17783531',  'ocm32048420', false),
  ('ocm32040989',  'ocm32048420', false),
  ('ocm17783527',  'ocm32048420', false),
  ('CTRG95-B4674', 'ocm32048420', false),
  ('ocm22272281',  'ocm18430360', true),
  ('CTRG95-B3921', 'ocm18430360', true),
  ('ocm22272272',  'ocm18430360', true),
  ('CTRG95-B2138', 'ocm18430360', true),
  ('CTRG99-B485',  'ocm18430360', true)
) AS o (bibliographicid, glossed_bibliographicid, derivative)
JOIN moml.editions t ON t.bibliographicid = o.glossed_bibliographicid
WHERE e.bibliographicid = o.bibliographicid;

DELETE FROM moml.works w
WHERE NOT EXISTS (SELECT 1 FROM moml.editions e WHERE e.work_id = w.work_id);

SELECT setval(pg_get_serial_sequence('moml.works', 'work_id'), (SELECT max(work_id) FROM moml.works));

-- The two titles as they were.
UPDATE moml.works w
SET title = x.title
FROM (VALUES
  ('ocm14442790', 'The second part of the Institutes of the laws of England'),
  ('ocm31898548', 'A treatise on the law of Scotland')
) AS x (bibliographicid, title)
JOIN moml.editions e USING (bibliographicid)
WHERE w.work_id = e.work_id;

ALTER TABLE moml.works DROP COLUMN IF EXISTS gloss;

COMMENT ON COLUMN moml.works.title IS
  'Main title of the work''s principal edition.';

ANALYZE moml.works, moml.editions;
