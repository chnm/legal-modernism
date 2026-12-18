-- migrate:up
SET ROLE = law_admin;

-- Give 24 groups of spellings a second reading, for the linker to choose
-- between by the citing book's date and country (issue #461), and correct the
-- dates of eight reporters that the choice depends on.
--
-- Every row here is a statement about a reporter: which reporter a spelling
-- means in a book too old to cite the one the whitelist names, or in a British
-- book, and when a reporter began. They were proposed from the pattern of
-- citations, not from the books, and each is set out for review as a numbered
-- row on issue #489. A row answered no there is to be removed before this is
-- applied.
--
-- 1. Second readings. legalhist.whitelist.fallback_standard is the reporter a
--    spelling means when it does not mean its own (issue #358). The linker
--    drops a reading whose reporter began after the citing document, and in a
--    British treatise tries a British reporter first. The counts are citations
--    in moml_citations on 2026-12-01: in books older than the spelling's own
--    reporter, and in British books.
--
-- 2. Dates. legalhist.reporters.year_start is the first year of a reporter.
--    Where it is later than books that plainly cite the reporter, the date is
--    wrong, or the row describes another reporter than the one its citations
--    reach.

-- 1. Second readings. Only a spelling with no second reading yet is touched.
UPDATE legalhist.whitelist w
SET fallback_standard = v.fallback
FROM (VALUES
  -- spelling,      second reading      -- own reporter (first year): what the spelling is in an older or a British book
  ('N. R.',         'Bos & Pul'),       -- New Reports (1862): Bosanquet & Puller's New Reports, 1804-07; 9,660 in older books
  ('New Rep.',      'Bos & Pul'),
  ('New R.',        'Bos & Pul'),
  ('B. R.',         'N.B.R.'),          -- American Bankruptcy Reports (1889): National Bankruptcy Register, 1867-82; 32,054
  ('Bank. Reg.',    'N.B.R.'),
  ('Ch.',           'L.R. Ch. App.'),   -- Chancery Division by year (1891): Law Reports, Chancery Appeals, 1865-75; 30,337
  ('Bur.',          'Burr'),            -- Burnett's Wisconsin (1842): Burrow, 1757-71; 8,425
  ('Burnet',        'Burr'),
  ('Wash.',         'Wash. C. C.'),     -- Washington Reports (1889): Washington's Circuit Court Reports, 1803-27; 6,776
  ('S. D.',         'Sh. and Dun.'),    -- South Dakota (1890): Shaw & Dunlop's Session Cases, 1821-38; 6,361
  ('S.D.',          'Sh. and Dun.'),
  ('Corn.',         'Com'),             -- Comstock (1847): Comyns, 1695-1741, "Com." as the OCR reads it; 7,878
  ('Cornst.',       'Com'),
  ('Win.',          'Winch'),           -- Winston's North Carolina (1863): Winch, 1621-25; 5,624
  ('S. & S.',       'Sim & St'),        -- Searle & Smith (1859): Simons & Stuart, 1822-26; 3,058
  ('S. & St.',      'Sim & St'),
  ('Phil.',         'Phill'),           -- Phillips' North Carolina Law (1866): Phillimore's Ecclesiastical, 1809-21; 3,125
  ('Foster',        'Fost'),            -- Foster's Legal Chronicle (1873): Foster's Crown Cases, 1743-61; 2,853
  ('Cart.',         'Cart'),            -- Carter's Indiana (1848): Carter's Common Pleas, 1664-76; 2,519
  ('Carter',        'Cart'),
  ('Black',         'Black W'),         -- Black's U.S. Reports (1861): William Blackstone, 1746-80; 2,224
  ('Black.',        'Black W'),
  ('Wilson',        'Wils KB'),         -- Wilson's Indianapolis Superior Court (1871): Wilson's King's Bench, 1742-74; 1,302
  ('Ohio N. S.',    'Ohio St.'),        -- Ohio Circuit Court, new series (1901): Ohio State Reports, 1852-; 3,553
  ('Ohio, N. S.',   'Ohio St.'),
  ('Ohio (N. S.)',  'Ohio St.'),
  ('Ohio, (N. S.)', 'Ohio St.'),
  ('Ohio, N. s.',   'Ohio St.'),
  ('Sw.',           'Swans'),           -- Swabey's Admiralty (1855): Swanston, 1818-19; 777 older, 5,478 in British books
  ('Swan.',         'Swans'),           -- Swan's Tennessee (1851): Swanston; 885 older, 700 British
  ('Cow.',          'Cowp'),            -- Cowen's New York (1823): Cowper, 1774-78; 1,248 British
  ('C. & M.',       'Cr & M'),          -- Carrington & Marshman (1840): Crompton & Meeson, 1832-34; 445 older
  ('C. D.',         'L.R.Ch.'),         -- Ohio Circuit Decisions (1885): Chancery Division, 1875-90; 1,032 older, 49,463 British
  ('Lea.',          'Leach'),           -- Lea's Tennessee (1878): Leach's Crown Cases, 1730-1815; 596 older, 650 British
  ('John.',         'Johns'),           -- Johnson's New York: Johnson's Vice-Chancellor's Reports, 1859; 5,076 British
  ('F.',            'Fraser'),          -- Federal Reporter: Fraser's Session Cases, 1898-1906; 599 British
  ('B. & B.',       'Br & B')           -- Ball & Beatty (Irish Chancery): Broderip & Bingham, 1819-22; chosen by the printed name
) AS v(spelling, fallback)
WHERE w.reporter_found = v.spelling
  AND w.fallback_standard IS NULL
  AND w.reporter_standard IS DISTINCT FROM v.fallback;

-- 2. Dates and descriptions of reporters.
UPDATE legalhist.reporters SET year_start = 1804 WHERE reporter_standard = 'Mass.' AND year_start = 1867;
UPDATE legalhist.reporters
SET reporter_title = 'Leach''s Crown Cases', jurisdiction = 'uk:cr', year_start = 1730, year_end = 1815
WHERE reporter_standard = 'Leach' AND reporter_title = 'Leach''s Club Cases';
UPDATE legalhist.reporters SET year_start = 1871 WHERE reporter_standard = 'Ins. L. J.' AND year_start = 1972;
UPDATE legalhist.reporters
SET reporter_title = 'American Law Reports, Annotated', jurisdiction = 'us:mc', year_start = 1919, year_end = NULL
WHERE reporter_standard = 'A.L.R.' AND reporter_title = 'Administrative Law Reports';
UPDATE legalhist.reporters
SET reporter_title = 'Irish Jurist, New Series', year_start = 1855, year_end = 1867
WHERE reporter_standard = 'Ir. Jur. N. S.' AND year_start = 1966;
UPDATE legalhist.reporters SET year_start = 1868 WHERE reporter_standard = 'L. T. B.' AND year_start = 1898;
UPDATE legalhist.reporters SET year_start = 1822 WHERE reporter_standard = 'E.C.L.R.' AND year_start = 1865;

-- "Harr. (Del.)" is Harrington's Delaware Reports of 1832-55, not W. W.
-- Harrington's of 1919-39: 6,195 citations in books older than 1919.
UPDATE legalhist.whitelist
SET reporter_standard = 'Harr.'
WHERE reporter_standard = 'W.W. Harr.'
  AND reporter_found IN ('Har. (Del.)', 'Harr. (Del.)', 'Harr. (Del.),', 'Harring. (Del.)', 'Harring. Del.', 'IIarr. (Del.)', 'Ilarr. (Del.)', 'llarr. (Del.)', 'llarring. Del.');

-- migrate:down
SET ROLE = law_admin;

UPDATE legalhist.whitelist
SET reporter_standard = 'W.W. Harr.'
WHERE reporter_standard = 'Harr.'
  AND reporter_found IN ('Har. (Del.)', 'Harr. (Del.)', 'Harr. (Del.),', 'Harring. (Del.)', 'Harring. Del.', 'IIarr. (Del.)', 'Ilarr. (Del.)', 'llarr. (Del.)', 'llarring. Del.');

UPDATE legalhist.reporters SET year_start = 1865 WHERE reporter_standard = 'E.C.L.R.' AND year_start = 1822;
UPDATE legalhist.reporters SET year_start = 1898 WHERE reporter_standard = 'L. T. B.' AND year_start = 1868;
UPDATE legalhist.reporters
SET reporter_title = 'Irish Jurist (New Series – journal)', year_start = 1966, year_end = NULL
WHERE reporter_standard = 'Ir. Jur. N. S.' AND year_start = 1855;
UPDATE legalhist.reporters
SET reporter_title = 'Administrative Law Reports', jurisdiction = 'uk:kb', year_start = 1954, year_end = 1967
WHERE reporter_standard = 'A.L.R.' AND reporter_title = 'American Law Reports, Annotated';
UPDATE legalhist.reporters SET year_start = 1972 WHERE reporter_standard = 'Ins. L. J.' AND year_start = 1871;
UPDATE legalhist.reporters
SET reporter_title = 'Leach''s Club Cases', jurisdiction = 'uk:mc', year_start = 1879, year_end = NULL
WHERE reporter_standard = 'Leach' AND reporter_title = 'Leach''s Crown Cases';
UPDATE legalhist.reporters SET year_start = 1867 WHERE reporter_standard = 'Mass.' AND year_start = 1804;

UPDATE legalhist.whitelist w
SET fallback_standard = NULL
FROM (VALUES
  ('N. R.', 'Bos & Pul'), ('New Rep.', 'Bos & Pul'), ('New R.', 'Bos & Pul'),
  ('B. R.', 'N.B.R.'), ('Bank. Reg.', 'N.B.R.'),
  ('Ch.', 'L.R. Ch. App.'),
  ('Bur.', 'Burr'), ('Burnet', 'Burr'),
  ('Wash.', 'Wash. C. C.'),
  ('S. D.', 'Sh. and Dun.'), ('S.D.', 'Sh. and Dun.'),
  ('Corn.', 'Com'), ('Cornst.', 'Com'),
  ('Win.', 'Winch'),
  ('S. & S.', 'Sim & St'), ('S. & St.', 'Sim & St'),
  ('Phil.', 'Phill'),
  ('Foster', 'Fost'),
  ('Cart.', 'Cart'), ('Carter', 'Cart'),
  ('Black', 'Black W'), ('Black.', 'Black W'),
  ('Wilson', 'Wils KB'),
  ('Ohio N. S.', 'Ohio St.'), ('Ohio, N. S.', 'Ohio St.'), ('Ohio (N. S.)', 'Ohio St.'), ('Ohio, (N. S.)', 'Ohio St.'), ('Ohio, N. s.', 'Ohio St.'),
  ('Sw.', 'Swans'), ('Swan.', 'Swans'),
  ('Cow.', 'Cowp'),
  ('C. & M.', 'Cr & M'),
  ('C. D.', 'L.R.Ch.'),
  ('Lea.', 'Leach'),
  ('John.', 'Johns'),
  ('F.', 'Fraser'),
  ('B. & B.', 'Br & B')
) AS v(spelling, fallback)
WHERE w.reporter_found = v.spelling
  AND w.fallback_standard = v.fallback;
