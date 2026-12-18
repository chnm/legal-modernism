-- migrate:up
SET ROLE = law_admin;

-- Add six reporters whose citations are read as another reporter, and stop
-- reading two treatises as reports (issue #494).
--
-- The spellings of six reporters with no row in legalhist.reporters are
-- mapped to a neighbour with a similar abbreviation: Cox's Criminal Cases to
-- Cox's Chancery Reports, the Kentucky Law Reporter to the Kentucky Reports,
-- Metcalfe's Kentucky Reports to Metcalf's Massachusetts. Their citations
-- then miss, or link to whatever case begins at that volume and page of the
-- neighbour: 12,000 links in moml_citations on 2026-12-01 are of that kind.
-- Each reporter gets a row of its own. CAP holds Metcalfe's four volumes as
-- 58-61 Ky., and 949 cases under "Ky. L. Rptr."; the other four are in no
-- source, and their citations become eligible for stubs.
--
-- Wentworth's System of Pleading is a book of forms and Chitty's Pleading a
-- treatise; spellings of both are read as reports and linked to stubs.
--
-- Every row is a statement about a reporter, set out for review as a numbered
-- row on issue #494, where every row was confirmed on 2026-12-18. Row 9 of
-- that issue proposed no change to "Chit.", abbreviated, and none is made:
-- across the treatises 78% of its citations follow a case name, as those of a
-- reporter do (87% for "B. & Ald.") and those of a treatise do not (13% for
-- "Chit. Pl.").

-- 1. The reporters.
INSERT INTO legalhist.reporters (reporter_standard, reporter_title, level, jurisdiction, year_start, year_end, single_vol, type, reporter_cap)
VALUES
  ('Cox C.C.',        'Cox''s Criminal Law Cases',                   'national', 'uk:cr', 1843, 1941, false, 'nominate',    NULL),
  ('Ky. L. Rptr.',    'Kentucky Law Reporter',                       'state',    'us:ky', 1880, 1908, false, 'specialized', 'Ky. L. Rptr.'),
  ('Met. (Ky.)',      'Metcalfe''s Kentucky Reports',                'state',    'us:ky', 1858, 1863, false, 'nominate',    NULL),
  ('Ir. C.L.R.',      'Irish Common Law Reports',                    'national', 'uk:ir', 1849, 1866, false, 'official',    NULL),
  ('Ry. & Can. Cas.', 'Railway and Canal Cases',                     'national', 'uk:mc', 1835, 1854, false, 'specialized', NULL),
  ('L.R.C.C.R.',      'Law Reports, Crown Cases Reserved',           'national', 'uk:cr', 1865, 1875, false, 'official',    NULL)
ON CONFLICT (reporter_standard) DO NOTHING;

-- Metcalfe's four volumes are 58-61 Ky. in CAP: "1 Met. 1" and "58 Ky. 1"
-- are both Commonwealth v. Van Tuyl (1858) there.
INSERT INTO legalhist.reporters_diffvols (reporter_title, vol, cap_vol, cap_reporter, reporter_standard)
SELECT 'Metcalfe''s Kentucky Reports', v.vol, v.cap_vol, 'Ky.', 'Met. (Ky.)'
FROM (VALUES (1, 58), (2, 59), (3, 60), (4, 61)) AS v(vol, cap_vol)
WHERE NOT EXISTS (
  SELECT 1 FROM legalhist.reporters_diffvols d WHERE d.reporter_standard = 'Met. (Ky.)' AND d.vol = v.vol
);

-- 2. Spellings moved from the neighbour to the reporter itself.
UPDATE legalhist.whitelist SET reporter_standard = 'Cox C.C.'
WHERE reporter_found IN ('Cox C. C.', 'Cox, C. C.') AND reporter_standard = 'Cox';
UPDATE legalhist.whitelist SET reporter_standard = 'Ky. L. Rptr.'
WHERE reporter_found IN ('Ky. L. Rep.', 'Ky. Law Rep.', 'Ky. L.', 'Ky. L. R.') AND reporter_standard = 'Ky.';
UPDATE legalhist.whitelist SET reporter_standard = 'Met. (Ky.)'
WHERE reporter_found IN ('Met. (Ky.)', 'Met. (Ky.),', 'Metc. (Ky.)') AND reporter_standard = 'Met.';
UPDATE legalhist.whitelist SET reporter_standard = 'Ir. C.L.R.'
WHERE reporter_found IN ('Ir. C. L.', 'Ir. C. L. R.') AND reporter_standard = 'Ir. Eq. Rep.';
UPDATE legalhist.whitelist SET reporter_standard = 'Ir. C.L.R.'
WHERE reporter_found = 'I. C. L. R.' AND reporter_standard = 'I.C.C. Rep.';

-- "Railw. Cas." stays the American Railway Cases of 1854, and is the English
-- series in a book older than that or a British one (issue #461).
UPDATE legalhist.whitelist SET fallback_standard = 'Ry. & Can. Cas.'
WHERE reporter_found IN ('Railw. Cas.', 'Rail. Cas.') AND reporter_standard = 'Am. Ry. Cas.' AND fallback_standard IS NULL;

-- 3. Spellings the whitelist does not have.
INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk)
VALUES
  ('Cox C.C.', 'Cox C.C.', false), ('Cox, Cr. Cas.', 'Cox C.C.', false), ('Cox Cr. Cas.', 'Cox C.C.', false),
  ('Ir. C. L. Rep.', 'Ir. C.L.R.', false),
  ('L. R. C. C. R.', 'L.R.C.C.R.', false), ('L. R. C. C.', 'L.R.C.C.R.', false)
ON CONFLICT (reporter_found) DO NOTHING;

-- 4. Treatises read as reports. A bare "Chitty" before a page is Chitty on
--    Pleading far more often than Chitty's reports; with "Rep." after it, it
--    is the reports, and those spellings are listed so that they stay so.
INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk)
VALUES ('Chitty Rep.', 'Chit.', false), ('Chitty, Rep.', 'Chit.', false), ('Chitty R.', 'Chit.', false)
ON CONFLICT (reporter_found) DO NOTHING;
UPDATE legalhist.whitelist SET junk = true, reporter_standard = NULL
WHERE reporter_found IN ('Chitty,', 'Chitt. PI.') AND reporter_standard = 'Chit.';
UPDATE legalhist.whitelist SET junk = true, reporter_standard = NULL
WHERE reporter_found IN ('Ventw.', 'Wcntw.', 'Wenlw.', 'Went.', 'Wentv.', 'Wentw.', 'Weutw.') AND reporter_standard = 'Wentw.';

-- migrate:down
SET ROLE = law_admin;

UPDATE legalhist.whitelist SET junk = false, reporter_standard = 'Wentw.'
WHERE reporter_found IN ('Ventw.', 'Wcntw.', 'Wenlw.', 'Went.', 'Wentv.', 'Wentw.', 'Weutw.') AND junk;
UPDATE legalhist.whitelist SET junk = false, reporter_standard = 'Chit.'
WHERE reporter_found IN ('Chitty,', 'Chitt. PI.') AND junk;
DELETE FROM legalhist.whitelist
WHERE reporter_found IN ('Chitty Rep.', 'Chitty, Rep.', 'Chitty R.') AND reporter_standard = 'Chit.';

DELETE FROM legalhist.whitelist
WHERE reporter_found IN ('Cox C.C.', 'Cox, Cr. Cas.', 'Cox Cr. Cas.', 'Ir. C. L. Rep.', 'L. R. C. C. R.', 'L. R. C. C.')
  AND reporter_standard IN ('Cox C.C.', 'Ir. C.L.R.', 'L.R.C.C.R.');

UPDATE legalhist.whitelist SET fallback_standard = NULL
WHERE reporter_found IN ('Railw. Cas.', 'Rail. Cas.') AND fallback_standard = 'Ry. & Can. Cas.';

UPDATE legalhist.whitelist SET reporter_standard = 'I.C.C. Rep.'
WHERE reporter_found = 'I. C. L. R.' AND reporter_standard = 'Ir. C.L.R.';
UPDATE legalhist.whitelist SET reporter_standard = 'Ir. Eq. Rep.'
WHERE reporter_found IN ('Ir. C. L.', 'Ir. C. L. R.') AND reporter_standard = 'Ir. C.L.R.';
UPDATE legalhist.whitelist SET reporter_standard = 'Met.'
WHERE reporter_found IN ('Met. (Ky.)', 'Met. (Ky.),', 'Metc. (Ky.)') AND reporter_standard = 'Met. (Ky.)';
UPDATE legalhist.whitelist SET reporter_standard = 'Ky.'
WHERE reporter_found IN ('Ky. L. Rep.', 'Ky. Law Rep.', 'Ky. L.', 'Ky. L. R.') AND reporter_standard = 'Ky. L. Rptr.';
UPDATE legalhist.whitelist SET reporter_standard = 'Cox'
WHERE reporter_found IN ('Cox C. C.', 'Cox, C. C.') AND reporter_standard = 'Cox C.C.';

DELETE FROM legalhist.reporters_diffvols WHERE reporter_standard = 'Met. (Ky.)';
DELETE FROM legalhist.reporters
WHERE reporter_standard IN ('Cox C.C.', 'Ky. L. Rptr.', 'Met. (Ky.)', 'Ir. C.L.R.', 'Ry. & Can. Cas.', 'L.R.C.C.R.');
