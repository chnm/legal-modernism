-- migrate:up
SET ROLE = law_admin;

-- Read a spelling as its most likely reporter first and its alternate second
-- (issues #328 and #268).
--
-- Issue #328 listed whitelist rows that send a spelling which is one
-- reporter's own standard to another reporter, and #268 the citations that
-- fall past the end of a volume of William Robinson's Admiralty Reports and
-- the Cases in Chancery. Kellen Funk's answer on both (2026-12-18): match on
-- the most likely reporter first, then try an alternate.
--
-- Which reporter is the more likely was asked of the spelling's own
-- citations. TestWhitelistProbe read up to 400 of each spelling's citations
-- in production as every reporter it could mean, and counted the citations
-- that land on the first page of a case under the name printed with them.
-- The first reading here is the reporter with more of them and the second
-- the runner-up. The linker tries the second (whitelist.fallback_standard)
-- when the first has no such volume or the printed name is the second's case,
-- and never when the reporter began after the citing book.
--
-- 1. legalhist.reporters. The row `Holt` was titled Holt's Equity Reports,
--    but the English Reports key Holt's Nisi Prius Reports (1815-1817) as
--    `Holt 335` and his Equity Reports as `1 Holt Eq 1`. `Holt` becomes the
--    Nisi Prius Reports, a single volume, which the treatises cite as
--    `1 Holt 335`; the Equity Reports get their own row, `Holt Eq`.
--    single_vol also restores the detection of a bare `Holt 45`, lost when a
--    standard spelling began to trump an alternative one (issue #289).

UPDATE legalhist.reporters
SET reporter_title = 'Holt''s Nisi Prius Reports', jurisdiction = 'uk:np',
    year_start = 1815, year_end = 1817, single_vol = true
WHERE reporter_standard = 'Holt' AND reporter_title = 'Holt''s Equity Reports';

INSERT INTO legalhist.reporters (reporter_standard, reporter_title, level, jurisdiction, year_start, year_end, single_vol, type)
VALUES ('Holt Eq', 'Holt''s Equity Reports', 'national', 'uk:vc', 1845, 1845, false, 'nominate')
ON CONFLICT (reporter_standard) DO NOTHING;

UPDATE legalhist.reporters_abbreviations SET reporter_standard = 'Holt Eq'
WHERE reporter_standard = 'Holt' AND alt_abbr = 'Holt Eq.';

-- 2. legalhist.whitelist: the first reading, the second, and whether the
--    second is tried after any miss. The count is the spelling's citations in
--    the treatises.
--
--    `Rose` and `R.P.C.` were junk and are the reporters whose standard
--    spelling they are; no source holds either, so their citations go to the
--    stubs. `H. L.` after 1866 is the Law Reports' `L. R. 3 H. L. 330` with
--    the prefix lost more often than Clark's House of Lords Cases; the two
--    number their volumes side by side, so the second is tried after any
--    miss, as for `N. J.` (issue #331). A bare `Holt 45` is Holt's King's
--    Bench and `1 Holt 335` his Nisi Prius; the bare form is the commoner.
--    `Rob. Adm.` was William Robinson and is Christopher, whose six volumes
--    the citations number. `Adm.` is the Law Reports, Admiralty and
--    Ecclesiastical, and William Robinson where the name printed is his case.

UPDATE legalhist.whitelist w
SET reporter_standard = v.std, junk = v.junk, fallback_standard = v.fb, fallback_any_miss = v.any_miss
FROM (VALUES
  ('Rose', 'Rose', false, NULL, false),                    -- Rose's Bankruptcy Reports; `2 Rose, 269`; 20,465
  ('R.P.C.', 'R.P.C.', false, NULL, false),                -- its own standard spelling; 1,006
  ('Fost.', 'Fost', false, 'Fost.', false),                -- Foster's Crown Cases, then Foster's New Hampshire; 16,185
  ('H. L.', 'L. R. H. L.', false, 'HLC', true),            -- the Law Reports' appeals, then House of Lords Cases; 12,729
  ('N. & M.', 'Nev. & M.', false, 'Nott & McC.', false),   -- Nevile & Manning, then Nott & McCord; 11,552
  ('Johns', 'Johns.', false, 'Johns', false),              -- Johnson's New York, then Johnson's Chancery (England); 5,096
  ('Stew.', 'Stew.', false, 'Stewart', false),             -- Stewart's Alabama, then Stewart's New Jersey Equity; 3,414
  ('Green', 'Green', false, 'Green Eq.', false),           -- Green's New Jersey Law, then his Chancery; 2,368
  ('Com. Cas.', 'Com. Cas.', false, 'Com', false),         -- Commercial Cases, then Comyns before 1895; 1,844
  ('Rob. Adm.', 'C Rob', false, 'W Rob', false),           -- Christopher Robinson, then William; 1,554
  ('Holt', 'Holt KB', false, 'Holt', false),               -- Holt's King's Bench, then his Nisi Prius; 1,378
  ('Holt.', 'Holt KB', false, 'Holt', false),              -- 95
  ('Holt,', 'Holt KB', false, 'Holt', false),
  ('Walk.', 'Walk.', false, 'Walker', false),              -- Walker's Pennsylvania, then Walker's Mississippi; 471
  ('Freem. Ch.', 'Freem. Ch.', false, 'Freem Chy', false), -- Freeman's Mississippi Chancery, then Freeman's Chancery; 465
  ('Green.', 'Green', false, 'Green.', false),             -- Green's New Jersey Law, then Greenleaf's Maine; 415
  ('Adm.', 'L.R.A.E.', false, 'W Rob', false),             -- `L. R. 2 Adm. 354` with the prefix lost, then W. Robinson; 411
  -- spellings that differ from one above only in their points and commas,
  -- which must read alike for an unlisted spelling of the same letters to
  -- be read at all (go/linker/spelling.go)
  ('H.L.', 'L. R. H. L.', false, 'HLC', true),
  ('N. & M.,', 'Nev. & M.', false, 'Nott & McC.', false),
  ('N. &M.', 'Nev. & M.', false, 'Nott & McC.', false),
  ('Johns.', 'Johns.', false, 'Johns', false),
  ('Johns,', 'Johns.', false, 'Johns', false),
  ('Johns.,', 'Johns.', false, 'Johns', false),
  ('Johns..', 'Johns.', false, 'Johns', false),
  ('.Johns.', 'Johns.', false, 'Johns', false),
  ('Fost', 'Fost', false, 'Fost.', false),
  ('Stew.)', 'Stew.', false, 'Stewart', false),
  ('Bar. N.', 'Bar N', false, NULL, false),
  ('Bar N', 'Bar N', false, NULL, false)                   -- the English Reports' own key for Barnes' Notes; 0
) AS v(spelling, std, junk, fb, any_miss)
WHERE w.reporter_found = v.spelling;

-- 3. Spellings of the same reporters that the whitelist lacked.

INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk, fallback_standard)
SELECT v.reporter_found, v.reporter_standard, false, v.fallback_standard
FROM (VALUES
  ('Holt, N. P. C.', 'Holt', NULL),
  ('Holt, N. P.', 'Holt', NULL),
  ('Holt N. P.', 'Holt', NULL),
  ('Holt, C. N. P.', 'Holt', NULL),
  ('Holt, N. P. R.', 'Holt', NULL),
  ('Holt N. P. C.', 'Holt', NULL),
  ('Holt C. N. P.', 'Holt', NULL),
  ('Holt N. P. R.', 'Holt', NULL),
  ('Holt. N. P.', 'Holt', NULL),
  ('Holt. N. P. C.', 'Holt', NULL),
  ('Holt, N. P. Rep.', 'Holt', NULL),
  ('Holt Eq.', 'Holt Eq', NULL),
  ('Rob. Adm. Rep.', 'C Rob', 'W Rob'),
  ('Rob. Adm. R.', 'C Rob', 'W Rob'),
  ('C. Rob. Adm. Rep.', 'C Rob', NULL)
) AS v(reporter_found, reporter_standard, fallback_standard)
WHERE NOT EXISTS (SELECT 1 FROM legalhist.whitelist w WHERE w.reporter_found = v.reporter_found);

-- migrate:down
SET ROLE = law_admin;

-- 3.
DELETE FROM legalhist.whitelist w
USING (VALUES
  ('Holt, N. P. C.', 'Holt', NULL),
  ('Holt, N. P.', 'Holt', NULL),
  ('Holt N. P.', 'Holt', NULL),
  ('Holt, C. N. P.', 'Holt', NULL),
  ('Holt, N. P. R.', 'Holt', NULL),
  ('Holt N. P. C.', 'Holt', NULL),
  ('Holt C. N. P.', 'Holt', NULL),
  ('Holt N. P. R.', 'Holt', NULL),
  ('Holt. N. P.', 'Holt', NULL),
  ('Holt. N. P. C.', 'Holt', NULL),
  ('Holt, N. P. Rep.', 'Holt', NULL),
  ('Holt Eq.', 'Holt Eq', NULL),
  ('Rob. Adm. Rep.', 'C Rob', 'W Rob'),
  ('Rob. Adm. R.', 'C Rob', 'W Rob'),
  ('C. Rob. Adm. Rep.', 'C Rob', NULL)
) AS v(reporter_found, reporter_standard, fallback_standard)
WHERE w.reporter_found = v.reporter_found AND w.reporter_standard = v.reporter_standard;

-- 2.
UPDATE legalhist.whitelist w
SET reporter_standard = v.std, junk = v.junk, fallback_standard = v.fb, fallback_any_miss = v.any_miss
FROM (VALUES
  ('Rose', NULL, true, NULL, false),
  ('R.P.C.', NULL, true, NULL, false),
  ('Fost.', 'Fost', false, NULL, false),
  ('H. L.', 'HLC', false, NULL, false),
  ('N. & M.', 'Nott & McC.', false, NULL, false),
  ('Johns', 'Johns.', false, NULL, false),
  ('Stew.', 'Stewart', false, 'Stew.', false),
  ('Green', 'Green.', false, NULL, false),
  ('Com. Cas.', 'Com', false, NULL, false),
  ('Rob. Adm.', 'W Rob', false, NULL, false),
  ('Holt', 'Holt KB', false, NULL, false),
  ('Holt.', 'Holt KB', false, NULL, false),
  ('Holt,', 'Holt', false, NULL, false),
  ('Walk.', 'Walker', false, NULL, false),
  ('Freem. Ch.', 'Freem Chy', false, NULL, false),
  ('Green.', 'Green', false, NULL, false),
  ('Adm.', 'W Rob', false, NULL, false),
  ('H.L.', 'HLC', false, NULL, false),
  ('N. & M.,', 'Nott & McC.', false, NULL, false),
  ('N. &M.', 'Nott & McC.', false, NULL, false),
  ('Johns.', 'Johns.', false, NULL, false),
  ('Johns,', 'Johns.', false, NULL, false),
  ('Johns.,', 'Johns.', false, NULL, false),
  ('Johns..', 'Johns.', false, NULL, false),
  ('.Johns.', 'Johns.', false, NULL, false),
  ('Fost', 'Fost', false, NULL, false),
  ('Stew.)', 'Stewart', false, NULL, false),
  ('Bar. N.', 'Barn C', false, NULL, false),
  ('Bar N', 'Barn C', false, NULL, false)
) AS v(spelling, std, junk, fb, any_miss)
WHERE w.reporter_found = v.spelling;

-- 1. A stub made for the Equity Reports since would keep the row from going.
UPDATE legalhist.reporters_abbreviations SET reporter_standard = 'Holt'
WHERE reporter_standard = 'Holt Eq' AND alt_abbr = 'Holt Eq.';
DELETE FROM legalhist.stub_cases WHERE reporter_standard = 'Holt Eq';
DELETE FROM legalhist.reporters WHERE reporter_standard = 'Holt Eq';
UPDATE legalhist.reporters
SET reporter_title = 'Holt''s Equity Reports', jurisdiction = 'uk:vc',
    year_start = 1845, year_end = NULL, single_vol = NULL
WHERE reporter_standard = 'Holt' AND reporter_title = 'Holt''s Nisi Prius Reports';
