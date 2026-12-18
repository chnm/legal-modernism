-- migrate:up
SET ROLE = law_admin;

-- Add 17 reporters that the English Reports hold and legalhist.reporters
-- lacks, with the spellings that reach them (issue #492).
--
-- The linker builds an English cite from a reporter's reporter_standard and
-- looks it up among english_reports.cases.er_parallel_cite, so a reporter is
-- reachable only if it has a row whose reporter_standard is the English
-- Reports' own abbreviation of it. Seventeen reporters with twenty cases or
-- more in the English Reports, 6,300 cases in all, have no such row: Collyer
-- is "Coll" there and nowhere in the table, and the table's row for Brownlow
-- & Goldesborough is "Brownl" where the English Reports say "Br & Gold". No
-- citation to any of them can link.
--
-- Every row is a statement about a reporter -- its name, its years, how the
-- treatises spell it -- proposed from the English Reports' data and the
-- spellings found in the corpus, and set out for review as a numbered row on
-- issue #492. A row answered no there is to be removed before this is applied.
--
-- The citation counts in the notes are moml_citations on 2026-12-01.

-- 1. The reporters. reporter_standard is the English Reports' abbreviation.
INSERT INTO legalhist.reporters (reporter_standard, reporter_title, level, jurisdiction, year_start, year_end, single_vol, type)
VALUES
  ('Coll',         'Collyer''s Chancery Cases',                                  'national', 'uk:ch', 1844, 1846, false, 'nominate'),
  ('Curt',         'Curteis''s Ecclesiastical Reports',                          'national', 'uk:ec', 1834, 1844, false, 'nominate'),
  ('Keny',         'Lord Kenyon''s Notes of Cases, King''s Bench',               'national', 'uk:kb', 1753, 1759, false, 'nominate'),
  ('Sim NS',       'Simons''s Vice-Chancellor''s Reports, New Series',           'national', 'uk:vc', 1850, 1852, false, 'nominate'),
  ('Plowden',      'Plowden''s Commentaries',                                    'national', 'uk:kb', 1550, 1580, false, 'nominate'),
  ('And',          'Anderson''s Common Pleas Reports',                           'national', 'uk:cp', 1534, 1605, false, 'nominate'),
  ('Rep Ch',       'Reports in Chancery',                                        'national', 'uk:ch', 1615, 1712, false, 'nominate'),
  ('Rob Ecc',      'Robertson''s Ecclesiastical Reports',                        'national', 'uk:ec', 1844, 1853, false, 'nominate'),
  ('Moo PC NS',    'Moore''s Privy Council Cases, New Series',                   'national', 'uk:pc', 1862, 1873, false, 'nominate'),
  ('Moo Ind App',  'Moore''s Indian Appeals',                                    'national', 'uk:pc', 1836, 1872, false, 'nominate'),
  ('H & Tw',       'Hall & Twells''s Chancery Reports',                          'national', 'uk:ch', 1849, 1850, false, 'nominate'),
  ('Sp Ecc & Ad',  'Spinks''s Ecclesiastical and Admiralty Reports',             'national', 'uk:ec', 1853, 1855, false, 'nominate'),
  ('Add',          'Addams''s Ecclesiastical Reports',                           'national', 'uk:ec', 1822, 1826, false, 'nominate'),
  ('Act',          'Acton''s Prize Cases',                                       'national', 'uk:pc', 1809, 1811, false, 'nominate'),
  ('Coop T Cott',  'Cooper''s Chancery Cases tempore Cottenham',                 'national', 'uk:ch', 1846, 1848, false, 'nominate'),
  ('Br & Gold',    'Brownlow & Goldesborough''s Common Pleas Reports',           'national', 'uk:cp', 1569, 1624, false, 'nominate'),
  ('Ves Jun Supp', 'Hovenden''s Supplement to Vesey Junior''s Chancery Reports', 'national', 'uk:ch', 1789, 1817, false, 'nominate')
ON CONFLICT (reporter_standard) DO NOTHING;

-- 2. Spellings the whitelist does not have.
INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk)
VALUES
  ('Coll. C. C.', 'Coll', false), ('Collyer', 'Coll', false), ('Coll. Ch.', 'Coll', false),
  ('Curteis', 'Curt', false), ('Curt. Ecc.', 'Curt', false), ('Curt. Eccl.', 'Curt', false),
  ('Ld. Ken.', 'Keny', false), ('Keny.', 'Keny', false), ('Kenyon', 'Keny', false), ('Ld. Kenyon', 'Keny', false),
  ('Sim. (N. S.)', 'Sim NS', false), ('Sim. N.S.', 'Sim NS', false),
  ('Plow.', 'Plowden', false), ('Plowden', 'Plowden', false), ('Plowd. Com.', 'Plowden', false), ('Plow. Com.', 'Plowden', false),
  ('Anders.', 'And', false), ('Anderson', 'And', false),
  ('Rep. in Ch.', 'Rep Ch', false),
  ('Rob. Ecc.', 'Rob Ecc', false), ('Rob. Eccl.', 'Rob Ecc', false),
  ('Moo. P. C. N. S.', 'Moo PC NS', false), ('Moo. P. C. (N. S.)', 'Moo PC NS', false), ('Moore P. C. N. S.', 'Moo PC NS', false),
  ('Moo. Ind. App.', 'Moo Ind App', false), ('Moo. I. A.', 'Moo Ind App', false), ('Moore Ind. App.', 'Moo Ind App', false),
  ('Hall & Tw.', 'H & Tw', false), ('Hall & T.', 'H & Tw', false),
  ('Spinks', 'Sp Ecc & Ad', false), ('Spinks Ecc. & Adm.', 'Sp Ecc & Ad', false), ('Sp. Ecc. & Ad.', 'Sp Ecc & Ad', false),
  ('Addams', 'Add', false), ('Add. Ecc.', 'Add', false), ('Add. Eccl.', 'Add', false),
  ('Acton', 'Act', false), ('Act.', 'Act', false),
  ('Coop. t. Cott.', 'Coop T Cott', false), ('Coop. temp. Cott.', 'Coop T Cott', false), ('Coop. C. C.', 'Coop T Cott', false),
  ('Brownl. & G.', 'Br & Gold', false), ('Brownl. & Golds.', 'Br & Gold', false), ('Br. & Gold.', 'Br & Gold', false),
  ('Hov. Supp.', 'Ves Jun Supp', false), ('Ves. Jun. Supp.', 'Ves Jun Supp', false)
ON CONFLICT (reporter_found) DO NOTHING;

-- 3. Spellings the whitelist junks, which are these reporters: 5,313 citations.
UPDATE legalhist.whitelist SET junk = false, reporter_standard = 'Sim NS'  WHERE reporter_found = 'Sim. N. S.' AND junk;
UPDATE legalhist.whitelist SET junk = false, reporter_standard = 'Plowden' WHERE reporter_found = 'Plowd.'     AND junk;
UPDATE legalhist.whitelist SET junk = false, reporter_standard = 'Rep Ch'  WHERE reporter_found = 'Rep. Ch.'   AND junk;
UPDATE legalhist.whitelist SET junk = false, reporter_standard = 'H & Tw'  WHERE reporter_found = 'H. & Tw.'   AND junk;

-- 4. Spellings read as another reporter. "Coll." is read as Colles's Cases
--    in Parliament, one volume of 1697-1713; with a volume before it, it is
--    Collyer, and Colles stays as its second reading (17,119 citations, of
--    which 1,502 link). "Brownl." is read as the table's own row for Brownlow
--    & Goldesborough, whose name the English Reports do not use (4,272).
UPDATE legalhist.whitelist SET reporter_standard = 'Coll', fallback_standard = 'Colles'
WHERE reporter_found = 'Coll.' AND reporter_standard = 'Colles' AND fallback_standard IS NULL;
UPDATE legalhist.whitelist SET reporter_standard = 'Br & Gold'
WHERE reporter_found = 'Brownl.' AND reporter_standard = 'Brownl';

-- 5. Spellings that keep their reading and gain a second (issue #461), used
--    when the book is older than the first reporter or is British. "Curt."
--    is Curtis's Circuit Court Reports of 1851, and Curteis before or in
--    Britain (14,210 citations); "Add." is Addison's Pennsylvania Reports,
--    and Addams in Britain (7,592); "Ch. Rep." is the Chancery Division of
--    1875, and the Reports in Chancery before (4,734).
UPDATE legalhist.whitelist SET fallback_standard = 'Curt'   WHERE reporter_found IN ('Curt.', 'Curt') AND reporter_standard = 'Curt.' AND fallback_standard IS NULL;
UPDATE legalhist.whitelist SET fallback_standard = 'Add'    WHERE reporter_found = 'Add.'     AND reporter_standard = 'Add.'    AND fallback_standard IS NULL;
UPDATE legalhist.whitelist SET fallback_standard = 'Rep Ch' WHERE reporter_found = 'Ch. Rep.' AND reporter_standard = 'L.R.Ch.' AND fallback_standard IS NULL;

-- migrate:down
SET ROLE = law_admin;

UPDATE legalhist.whitelist SET fallback_standard = NULL WHERE reporter_found = 'Ch. Rep.' AND fallback_standard = 'Rep Ch';
UPDATE legalhist.whitelist SET fallback_standard = NULL WHERE reporter_found = 'Add.' AND fallback_standard = 'Add';
UPDATE legalhist.whitelist SET fallback_standard = NULL WHERE reporter_found IN ('Curt.', 'Curt') AND fallback_standard = 'Curt';

UPDATE legalhist.whitelist SET reporter_standard = 'Brownl' WHERE reporter_found = 'Brownl.' AND reporter_standard = 'Br & Gold';
UPDATE legalhist.whitelist SET reporter_standard = 'Colles', fallback_standard = NULL
WHERE reporter_found = 'Coll.' AND reporter_standard = 'Coll';

UPDATE legalhist.whitelist SET junk = true, reporter_standard = NULL WHERE reporter_found = 'H. & Tw.'   AND reporter_standard = 'H & Tw';
UPDATE legalhist.whitelist SET junk = true, reporter_standard = NULL WHERE reporter_found = 'Rep. Ch.'   AND reporter_standard = 'Rep Ch';
UPDATE legalhist.whitelist SET junk = true, reporter_standard = NULL WHERE reporter_found = 'Plowd.'     AND reporter_standard = 'Plowden';
UPDATE legalhist.whitelist SET junk = true, reporter_standard = NULL WHERE reporter_found = 'Sim. N. S.' AND reporter_standard = 'Sim NS';

DELETE FROM legalhist.whitelist
WHERE reporter_standard IN ('Coll', 'Curt', 'Keny', 'Sim NS', 'Plowden', 'And', 'Rep Ch', 'Rob Ecc', 'Moo PC NS', 'Moo Ind App',
                            'H & Tw', 'Sp Ecc & Ad', 'Add', 'Act', 'Coop T Cott', 'Br & Gold', 'Ves Jun Supp')
  AND reporter_found IN (
    'Coll. C. C.', 'Collyer', 'Coll. Ch.', 'Curteis', 'Curt. Ecc.', 'Curt. Eccl.', 'Ld. Ken.', 'Keny.', 'Kenyon', 'Ld. Kenyon',
    'Sim. (N. S.)', 'Sim. N.S.', 'Plow.', 'Plowden', 'Plowd. Com.', 'Plow. Com.', 'Anders.', 'Anderson', 'Rep. in Ch.',
    'Rob. Ecc.', 'Rob. Eccl.', 'Moo. P. C. N. S.', 'Moo. P. C. (N. S.)', 'Moore P. C. N. S.', 'Moo. Ind. App.', 'Moo. I. A.',
    'Moore Ind. App.', 'Hall & Tw.', 'Hall & T.', 'Spinks', 'Spinks Ecc. & Adm.', 'Sp. Ecc. & Ad.', 'Addams', 'Add. Ecc.',
    'Add. Eccl.', 'Acton', 'Act.', 'Coop. t. Cott.', 'Coop. temp. Cott.', 'Coop. C. C.', 'Brownl. & G.', 'Brownl. & Golds.',
    'Br. & Gold.', 'Hov. Supp.', 'Ves. Jun. Supp.');

DELETE FROM legalhist.reporters
WHERE reporter_standard IN ('Coll', 'Curt', 'Keny', 'Sim NS', 'Plowden', 'And', 'Rep Ch', 'Rob Ecc', 'Moo PC NS', 'Moo Ind App',
                            'H & Tw', 'Sp Ecc & Ad', 'Add', 'Act', 'Coop T Cott', 'Br & Gold', 'Ves Jun Supp');
