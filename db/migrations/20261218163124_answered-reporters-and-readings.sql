-- migrate:up
SET ROLE = law_admin;

-- Carry out the answers of 2026-12-18 on issues #501 and #502, and bring the
-- whitelist seed of issue #499 into line with the answers on #489, #492 and
-- #494 (issue #479).
--
-- #501 asked which of 37 reports the treatises cite should get a row in
-- legalhist.reporters, and #502 how to read nine spellings that could be
-- either of two reporters. Both were answered "yes to all". The seed
-- (20261201045404) was built before any of the five questions was answered,
-- from the whitelist as it then stood, so some of what it seeded points at a
-- reporter the answers have since replaced.
--
-- Parts:
--
--   1. The 35 reporters of #501 that have no row yet. The other two, Plowden
--      and the Reports in Chancery, got theirs for #492 (20261201023744).
--      The issue gave no years for seven of them and no closing year for
--      four. Those are supplied here and were checked afterwards: the
--      Cardiff Index to Legal Abbreviations gives the same periods for Eagle
--      & Younge (1204-1825), Holmes (1870-1875), the Luzerne Legal Register
--      (1872-1886), New York Annotated Cases (1894-1908) and the Law Journal
--      Reports, Probate (1875-1946). The rest (Woolworth, Newberry, Deady,
--      Abbott's Admiralty, the Ohio decisions, the Ontario Law Reports) are
--      the usual dates for those reports and were not looked up. Only
--      year_start bears on linking, and only to choose between two readings
--      of one spelling, which none of these has.
--   2. The spellings found for them, and the spellings found for the
--      reporters of #492 and #494 that waited for those rows: the "pending"
--      lines of db/whitelist-candidates-probe.tsv. 75 spellings, 99,785 and
--      20,300 citations in moml_citations on 2026-12-01.
--   3. The nine readings of #502.
--   4. Seeded and older spellings that read a reporter #492 or #494 replaced.
--   5. Seeded spellings of a spelling that #489 or #494 gave a second
--      reading, which get the same second reading.
--   6. The kind of junk (issue #503) for the treatises #494 stopped reading as
--      reports.
--
-- Nothing links until the linkers are rerun. None of the reporters of part 1
-- is in a source, so their citations link to stubs, after the next make
-- db-stubs has made them.

-- 1. The reporters of #501. Titles, years and jurisdictions are as the issue
--    gave them and were confirmed there, with "c." dropped. The years of the
--    seven the issue gave no years for (E. & Y., Holmes, Woolw., Newb. Adm.,
--    Deady, Abb. Adm., Ohio S. & C.P. Dec.) and the closing years of Ont.
--    L.R., Luz. L. Reg., N.Y. Ann. Cas. and L.J.P. were added here and have
--    not been reviewed. year_end is NULL for a series that ran on past the
--    treatises. single_vol is false even for the reports of one volume:
--    every citation found gives the volume ("1 Holmes, 185"), and single_vol
--    would have the detector read the bare surname before any number as a
--    citation.
INSERT INTO legalhist.reporters (reporter_standard, reporter_title, level, jurisdiction, year_start, year_end, single_vol, type)
VALUES
  ('Ann. Cas.',             'American and English Annotated Cases',                         'national', 'us:mc', 1906, 1918, false, 'specialized'),
  ('Am. & Eng. R. Cas.',    'American and English Railroad Cases',                          'national', 'us:mc', 1879, 1895, false, 'specialized'),
  ('E. & Y.',               'Eagle & Younge''s Tithe Cases',                                'national', 'uk:mc', 1204, 1825, false, 'nominate'),
  ('Dunlop',                'Dunlop, Bell & Murray''s Session Cases (2nd Series)',          'national', 'uk:sc', 1838, 1862, false, 'nominate'),
  ('Am. & Eng. Corp. Cas.', 'American and English Corporation Cases',                       'national', 'us:mc', 1883, 1894, false, 'specialized'),
  ('Cal. I.A.C. Dec.',      'Decisions of the Industrial Accident Commission of California', 'state',   'us:ca', 1914, NULL, false, 'specialized'),
  ('Ry. & Corp. L.J.',      'Railway and Corporation Law Journal',                          'national', 'us:mc', 1887, 1892, false, 'specialized'),
  ('Con. & L.',             'Connor & Lawson''s Irish Chancery Reports',                    'national', 'uk:ir', 1841, 1843, false, 'nominate'),
  ('L.J.P.',                'Law Journal Reports, Probate, Divorce & Admiralty',            'national', 'uk:pd', 1875, 1946, false, 'specialized'),
  ('N.Y. St. Dep. Rep.',    'New York State Department Reports',                            'state',    'us:ny', 1913, NULL, false, 'specialized'),
  ('Cr. & Dix C.C.',        'Crawford & Dix''s Irish Circuit Cases',                        'national', 'uk:ir', 1839, 1846, false, 'nominate'),
  ('Holmes',                'Holmes''s United States Circuit Court Reports',                'national', 'us:us', 1870, 1875, false, 'nominate'),
  ('Ont. L.R.',             'Ontario Law Reports',                                          'national', 'uk:ca', 1901, 1931, false, 'specialized'),
  ('Sh. Ct. Rep.',          'Sheriff Court Reports',                                        'national', 'uk:sc', 1885, NULL, false, 'specialized'),
  ('City H. Rec.',          'Rogers''s City Hall Recorder',                                 'state',    'us:ny', 1816, 1822, false, 'nominate'),
  ('Ry. & Can. Tr. Cas.',   'Railway and Canal Traffic Cases',                              'national', 'uk:mc', 1855, NULL, false, 'specialized'),
  ('New Eng. Rep.',         'New England Reporter',                                         'national', 'us:mc', 1885, 1887, false, 'specialized'),
  ('Ir. R. C.L.',           'Irish Reports, Common Law Series',                             'national', 'uk:ir', 1867, 1878, false, 'official'),
  ('Luz. L. Reg.',          'Luzerne Legal Register',                                       'state',    'us:pa', 1872, 1886, false, 'specialized'),
  ('Woolw.',                'Woolworth''s United States Circuit Court Reports',             'national', 'us:us', 1863, 1869, false, 'nominate'),
  ('L.R. Sc. & Div.',       'Law Reports, Scotch and Divorce Appeals',                      'national', 'uk:sc', 1866, 1875, false, 'official'),
  ('Am. R.R. & Corp. Rep.', 'American Railroad and Corporation Reports',                    'national', 'us:mc', 1889, 1896, false, 'specialized'),
  ('Buck',                  'Buck''s Cases in Bankruptcy',                                  'national', 'uk:br', 1816, 1820, false, 'nominate'),
  ('Montg.',                'Montgomery County Law Reporter',                               'state',    'us:pa', 1885, NULL, false, 'specialized'),
  ('Tyr. & G.',             'Tyrwhitt & Granger''s Exchequer Reports',                      'national', 'uk:ex', 1835, 1836, false, 'nominate'),
  ('N.Y. Ann. Cas.',        'New York Annotated Cases',                                     'state',    'us:ny', 1894, 1908, false, 'specialized'),
  ('Grant Ch. (U.C.)',      'Grant''s Upper Canada Chancery Reports',                       'national', 'uk:ca', 1849, 1882, false, 'nominate'),
  ('Dec. Com. Pat.',        'Decisions of the Commissioner of Patents',                     'national', 'us:us', 1869, NULL, false, 'specialized'),
  ('D.L.R.',                'Dominion Law Reports',                                         'national', 'uk:ca', 1912, NULL, false, 'specialized'),
  ('Newb. Adm.',            'Newberry''s Admiralty Reports',                                'national', 'us:us', 1842, 1857, false, 'nominate'),
  ('Deady',                 'Deady''s United States Circuit and District Court Reports',    'national', 'us:us', 1859, 1869, false, 'nominate'),
  ('Ohio S. & C.P. Dec.',   'Ohio Superior and Common Pleas Decisions',                     'state',    'us:oh', 1894, 1920, false, 'specialized'),
  ('Ban. & A.',             'Banning & Arden''s Patent Cases',                              'national', 'us:us', 1874, 1881, false, 'nominate'),
  ('Vict. L.R.',            'Victorian Law Reports',                                        'national', 'uk:mc', 1875, NULL, false, 'specialized'),
  ('Abb. Adm.',             'Abbott''s Admiralty Reports',                                  'national', 'us:us', 1847, 1850, false, 'nominate')
ON CONFLICT (reporter_standard) DO NOTHING;

-- 2. Their spellings. A spelling that is some other reporter's standard
--    spelling belongs to that reporter (issue #289) and is not taken.
INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk)
SELECT v.reporter_found, v.reporter_standard, false
FROM (VALUES
  -- the reporters of part 1                         citations
  ('Am. & Eng. Ann. Cas.',   'Ann. Cas.'),             -- 2,031
  ('A. & E. Ann. Cas.',      'Ann. Cas.'),             -- 1,264
  ('Am. & Eng. R. Cas.',     'Am. & Eng. R. Cas.'),    -- 13,141
  ('Am. & Eng. R. R. Cas.',  'Am. & Eng. R. Cas.'),    -- 2,157
  ('Dunlop',                 'Dunlop'),                -- 487
  ('D.',                     'Dunlop'),                -- 3,273: "6 D., 399"
  ('D. B. M.',               'Dunlop'),                -- 1,283
  ('Am. & Eng. Corp. Cas.',  'Am. & Eng. Corp. Cas.'), -- 2,185
  ('Cal. I. A. C. Dec.',     'Cal. I.A.C. Dec.'),      -- 1,562
  ('Cal. Ind. Ace. Corn.',   'Cal. I.A.C. Dec.'),      -- 417: "Cal. Ind. Acc. Com." as the OCR reads it
  ('Ry. & Corp. L. J.',      'Ry. & Corp. L.J.'),      -- 1,293
  ('Rail. & Corp. L. J.',    'Ry. & Corp. L.J.'),      -- 676
  ('Con. & L.',              'Con. & L.'),             -- 713
  ('Con. & Law.',            'Con. & L.'),             -- 637
  ('Conn. & Laws.',          'Con. & L.'),             -- 443
  ('L. J. P. D. & A.',       'L.J.P.'),                -- 681
  ('L. J., P. M. & A.',      'L.J.P.'),                -- 523
  ('L. J. P. M. & A.',       'L.J.P.'),                -- 423
  ('N. Y. St. Dep. Rep.',    'N.Y. St. Dep. Rep.'),    -- 557
  ('Dep. Rep.',              'N.Y. St. Dep. Rep.'),    -- 807
  ('Cr. & Dix, C. C.',       'Cr. & Dix C.C.'),        -- 653
  ('Crawf. & Dix C. C.',     'Cr. & Dix C.C.'),        -- 579
  ('Holmes',                 'Holmes'),                -- 1,085
  ('Ont. L. Rep.',           'Ont. L.R.'),             -- 525
  ('Ont. L. R.',             'Ont. L.R.'),             -- 486
  ('Sh. Ct. Rep.',           'Sh. Ct. Rep.'),          -- 479
  ('Sh.Ct.Rep.',             'Sh. Ct. Rep.'),          -- 486
  ('City Hall Rec.',         'City H. Rec.'),          -- 441
  ('C. H. Rec.',             'City H. Rec.'),          -- 506
  ('Ry. & Can. Tr. Cas.',    'Ry. & Can. Tr. Cas.'),   -- 890
  ('New Eng. Rep.',          'New Eng. Rep.'),         -- 404
  ('N. Eng. Rep.',           'New Eng. Rep.'),         -- 430
  ('Ir. R. C. L.',           'Ir. R. C.L.'),           -- 830
  ('Luz. L. Reg.',           'Luz. L. Reg.'),          -- 327
  ('Luz. L. R.',             'Luz. L. Reg.'),          -- 485
  ('Woolw.',                 'Woolw.'),                -- 795
  ('L. R. Sc. App.',         'L.R. Sc. & Div.'),       -- 787
  ('Am. R. R. & Corp. Rep.', 'Am. R.R. & Corp. Rep.'), -- 783
  ('Buck',                   'Buck'),                  -- 762
  ('Montg.',                 'Montg.'),                -- 740
  ('Tyr. & G.',              'Tyr. & G.'),             -- 595
  ('N. Y. Ann. Cas.',        'N.Y. Ann. Cas.'),        -- 575
  ('Grant Ch. (U. C.)',      'Grant Ch. (U.C.)'),      -- 544
  ('Dec. Corn.',             'Dec. Com. Pat.'),        -- 531: "Dec. Com." as the OCR reads it
  ('D. L. R.',               'D.L.R.'),                -- 523
  ('Newb. Adm.',             'Newb. Adm.'),            -- 518
  ('Deady',                  'Deady'),                 -- 502
  ('Ohio S. & C. P. Dec.',   'Ohio S. & C.P. Dec.'),   -- 489
  ('Ban. & A.',              'Ban. & A.'),             -- 481
  ('Vict. L. R.',            'Vict. L.R.'),            -- 405
  ('Abb. Adm.',              'Abb. Adm.'),             -- 404
  -- the reporters of #492 and #494, whose other spellings those migrations list
  ('Add. Ec.',               'Add'),                   -- 549
  ('Curt. Ec.',              'Curt'),                  -- 656
  ('Moo. P. C. C., N. S.',   'Moo PC NS'),             -- 411
  ('Cox Crim. Cas.',         'Cox C.C.'),              -- 813
  ('Cox Cr. C.',             'Cox C.C.'),              -- 452
  ('Ir. Corn. Law Rep.',     'Ir. C.L.R.')             -- 644: "Ir. Com. Law Rep." as the OCR reads it
) AS v(reporter_found, reporter_standard)
WHERE NOT EXISTS (
    SELECT 1 FROM legalhist.reporters r
    WHERE r.reporter_standard = v.reporter_found AND r.reporter_standard <> v.reporter_standard
)
ON CONFLICT (reporter_found) DO NOTHING;

-- Two of the spellings are junk in the whitelist: "Ann. Cas." (20,521
-- citations) and "E. & Y." (5,400).
UPDATE legalhist.whitelist SET junk = false, reporter_standard = 'Ann. Cas.', junk_kind = NULL
WHERE reporter_found = 'Ann. Cas.' AND junk;
UPDATE legalhist.whitelist SET junk = false, reporter_standard = 'E. & Y.', junk_kind = NULL
WHERE reporter_found = 'E. & Y.' AND junk;

-- 3. The nine readings of #502, by its row numbers. Row 3, "Barn.", stays
--    junk as it is.
--
--    1. "P. & D." is the Law Reports, Probate & Divorce (14,818 citations).
--       It is junk now. The other possibility the issue gave, Perry &
--       Davison's reports of 1838-41, is its second reading, for the book too
--       old to cite the Law Reports (issue #461): 4,000 of the citations are
--       in books published before 1865, and on the replica a book of 1843
--       linked "3 P. & D. 211" to a stub of the Law Reports without it. The
--       row L.R.P.D. is dated from the Probate Division of 1875, but the
--       whitelist reads "L. R. P. & D.", the series of 1865-75, as it too,
--       so its first year is 1865.
UPDATE legalhist.whitelist SET junk = false, reporter_standard = 'L.R.P.D.', junk_kind = NULL, fallback_standard = 'Per. & D.'
WHERE reporter_found = 'P. & D.' AND junk;
UPDATE legalhist.reporters SET year_start = 1865 WHERE reporter_standard = 'L.R.P.D.' AND year_start = 1875;
--    2. "W. N." after a volume number is the Weekly Notes of Cases of
--       Pennsylvania (8,856 with "Weekly Notes"). It is junk now. All but 120
--       of its citations have a volume of 60 or less; the English Weekly
--       Notes are cited by year and have no row.
UPDATE legalhist.whitelist SET junk = false, reporter_standard = 'W.N.C.', junk_kind = NULL
WHERE reporter_found = 'W. N.' AND junk;
INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk)
VALUES
  ('Weekly Notes', 'W.N.C.',       false),
--    4-8. Gilbert's Chancery Reports, Sir Orlando Bridgman, Cases tempore
--       Talbot, Drury & Warren, and the Law Reports (Ireland).
  ('Gilb.',        'Gilb Rep',     false),  -- 1,684
  ('Bridg.',       'Bridg O',      false),  -- 1,418
  ('Forrester',    'Cas T Talbot', false),  -- 1,707
  ('Dru. & W.',    'Dru. & War.',  false),  -- 757
  ('Ir. Law R.',   'L.R.Ir.',      false)   -- 513
ON CONFLICT (reporter_found) DO NOTHING;
--    9. "B. R." keeps the American Bankruptcy Reports of 1899 and has the
--       National Bankruptcy Register of 1867-82 as its second reading
--       (20261201023152), which the citing book's date chooses (issue #461).
--       The same goes for its other spellings.
INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk, fallback_standard)
VALUES
  ('B. R',        'A.B.R.', false, 'N.B.R.'),  -- 849
  ('Bankr. Reg.', 'A.B.R.', false, 'N.B.R.')   -- 557
ON CONFLICT (reporter_found) DO NOTHING;

-- 4. Spellings that read a reporter #492 or #494 replaced. Those migrations
--    moved the spellings their issues listed; these are the same reporters
--    under spellings the whitelist had besides, or that the seed added on the
--    evidence of stubs made under the old reading.
--
--    Brownlow & Goldesborough is "Br & Gold" in the English Reports (#492,
--    rows 16 and 19).
UPDATE legalhist.whitelist SET reporter_standard = 'Br & Gold'
WHERE reporter_standard = 'Brownl'
  AND reporter_found IN ('BrownL', 'Brownl. & Gold.', 'Brownlow', 'Browul.');
--    Metcalfe's Kentucky Reports are not Metcalf's Massachusetts (#494, row 3).
UPDATE legalhist.whitelist SET reporter_standard = 'Met. (Ky.)'
WHERE reporter_standard = 'Met.'
  AND reporter_found IN ('Alet. (Ky.)', 'let. (Ky.)', 'lMet. (Ky.)', 'Mctc. (Ky.)', 'Metcalfe (Ky.)', 'Metcalf (Ky.)',
                         'Metcalf, Ky.', 'Metc. Ky.', 'Mete. (Ky.)', 'Mete. Ky.', 'Met. (IKy.)', 'Met. (Kv.)', 'Met. Kv.',
                         'Met. Ky.', 'Met. Ky. Rep.', 'Meto. (Ky.)', 'MIetc. (Ky.)', 'MIet. (Ky.)', 'Mote. (Ky.)', 'Mot. Ky.');
--    The Kentucky Law Reporter is not the Kentucky Reports (#494, row 2).
UPDATE legalhist.whitelist SET reporter_standard = 'Ky. L. Rptr.'
WHERE reporter_standard = 'Ky.'
  AND reporter_found IN ('Kv. L.', 'Ky. Law', 'Ky. Law,', 'Ky. Law R.', 'Ky. Law. Rep.', 'Ky. L. Itep.', 'Ky. L Rep.', 'Ky. L. Rep.,');
--    Cox's Criminal Cases are not Cox's Chancery Reports (#494, row 1).
UPDATE legalhist.whitelist SET reporter_standard = 'Cox C.C.'
WHERE reporter_standard = 'Cox' AND reporter_found IN ('Cox. C. C.', 'Cox Cr.');
--    The Irish Common Law Reports are not the Irish Equity Reports or the
--    Interstate Commerce Commission's (#494, row 4).
UPDATE legalhist.whitelist SET reporter_standard = 'Ir. C.L.R.'
WHERE (reporter_standard = 'Ir. Eq. Rep.' AND reporter_found IN ('Ir. B. C. L.', 'Ir. C. L. B.', 'Ir. C. L. I.', 'Ir. C. L. t.', 'Tr. C. L.'))
   OR (reporter_standard = 'I.C.C. Rep.' AND reporter_found IN ('I. C. L. B.', 'I. C. L. I.'));
--    Wentworth's System of Pleading is a book of forms (#494, row 8).
UPDATE legalhist.whitelist SET junk = true, reporter_standard = NULL, junk_kind = 'treatise'
WHERE reporter_standard = 'Wentw.'
  AND reporter_found IN ('Ient.', 'IWent.', 'Went. PL', 'WVent.', 'WVentw.');

-- 5. Seeded spellings of a spelling with a second reading. The seed read each
--    of these as the reporter of the spelling it is a misreading of, and the
--    second reading of that spelling goes with it: the English Railway and
--    Canal Cases for "Railw. Cas." (#494, row 5), Bosanquet & Puller's New
--    Reports for "New Rep.", the Chancery Appeals for "Ch.", William
--    Blackstone for "Black", the Chancery Division for "C. D." and the
--    National Bankruptcy Register for "Bank. Reg." (#489, rows 1, 2, 3, 13
--    and 20).
UPDATE legalhist.whitelist w
SET fallback_standard = v.fallback
FROM (VALUES
  ('ail. Cas.',   'Am. Ry. Cas.', 'Ry. & Can. Cas.'), ('Ba. Ca.',      'Am. Ry. Cas.', 'Ry. & Can. Cas.'),
  ('Bail. Ca.',   'Am. Ry. Cas.', 'Ry. & Can. Cas.'), ('Bail. Cas.',   'Am. Ry. Cas.', 'Ry. & Can. Cas.'),
  ('Bailw. C.',   'Am. Ry. Cas.', 'Ry. & Can. Cas.'), ('Bailw. Cas.',  'Am. Ry. Cas.', 'Ry. & Can. Cas.'),
  ('Ea. Ca.',     'Am. Ry. Cas.', 'Ry. & Can. Cas.'), ('Iailw. C.',    'Am. Ry. Cas.', 'Ry. & Can. Cas.'),
  ('Iailw. Cas.', 'Am. Ry. Cas.', 'Ry. & Can. Cas.'), ('Itailw. Cas.', 'Am. Ry. Cas.', 'Ry. & Can. Cas.'),
  ('la. Ca.',     'Am. Ry. Cas.', 'Ry. & Can. Cas.'), ('lail. Cas.',   'Am. Ry. Cas.', 'Ry. & Can. Cas.'),
  ('lailw. C.',   'Am. Ry. Cas.', 'Ry. & Can. Cas.'), ('lailw. Cas.',  'Am. Ry. Cas.', 'Ry. & Can. Cas.'),
  ('ltailw. Cas.', 'Am. Ry. Cas.', 'Ry. & Can. Cas.'), ('Rail. Cases', 'Am. Ry. Cas.', 'Ry. & Can. Cas.'),
  ('Railv. C.',   'Am. Ry. Cas.', 'Ry. & Can. Cas.'), ('Railv. Cas.',  'Am. Ry. Cas.', 'Ry. & Can. Cas.'),
  ('Railw. Cases', 'Am. Ry. Cas.', 'Ry. & Can. Cas.'), ('Railw. Cns.', 'Am. Ry. Cas.', 'Ry. & Can. Cas.'),
  ('R. Ca.',      'Am. Ry. Cas.', 'Ry. & Can. Cas.'), ('Rnilw. Cas.',  'Am. Ry. Cas.', 'Ry. & Can. Cas.'),
  ('Ry. Ca.',     'Am. Ry. Cas.', 'Ry. & Can. Cas.'),
  ('New B.',      'New Rep.',     'Bos & Pul'),       ('New I.',       'New Rep.',     'Bos & Pul'),
  ('New lep.',    'New Rep.',     'Bos & Pul'),
  ('Ch',          'Ch.',          'L.R. Ch. App.'),
  ('Ilack',       'Black',        'Black W'),         ('llack',        'Black',        'Black W'),
  ('CD.',         'Ohio Cir. Dec.', 'L.R.Ch.'),
  ('Bankr. Beg.', 'A.B.R.',       'N.B.R.')
) AS v(spelling, standard, fallback)
WHERE w.reporter_found = v.spelling
  AND w.reporter_standard = v.standard
  AND w.fallback_standard IS NULL;

-- 6. What kind of junk the treatises of #494 are (rows 7 and 8). "Chitty"
--    without its comma is listed too, so that the reading does not rest on
--    the spelling rules of issue #481 reaching the row "Chitty,".
UPDATE legalhist.whitelist SET junk_kind = 'treatise'
WHERE junk AND junk_kind IS NULL
  AND reporter_found IN ('Chitty,', 'Chitt. PI.', 'Ventw.', 'Wcntw.', 'Wenlw.', 'Went.', 'Wentv.', 'Wentw.', 'Weutw.');
INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk, junk_kind)
VALUES ('Chitty', NULL, true, 'treatise')
ON CONFLICT (reporter_found) DO NOTHING;

-- migrate:down
SET ROLE = law_admin;

-- 6.
DELETE FROM legalhist.whitelist WHERE reporter_found = 'Chitty' AND junk AND junk_kind = 'treatise';
UPDATE legalhist.whitelist SET junk_kind = NULL
WHERE junk AND junk_kind = 'treatise'
  AND reporter_found IN ('Chitty,', 'Chitt. PI.', 'Ventw.', 'Wcntw.', 'Wenlw.', 'Went.', 'Wentv.', 'Wentw.', 'Weutw.');

-- 5.
UPDATE legalhist.whitelist w
SET fallback_standard = NULL
FROM (VALUES
  ('ail. Cas.', 'Ry. & Can. Cas.'), ('Ba. Ca.', 'Ry. & Can. Cas.'), ('Bail. Ca.', 'Ry. & Can. Cas.'), ('Bail. Cas.', 'Ry. & Can. Cas.'),
  ('Bailw. C.', 'Ry. & Can. Cas.'), ('Bailw. Cas.', 'Ry. & Can. Cas.'), ('Ea. Ca.', 'Ry. & Can. Cas.'), ('Iailw. C.', 'Ry. & Can. Cas.'),
  ('Iailw. Cas.', 'Ry. & Can. Cas.'), ('Itailw. Cas.', 'Ry. & Can. Cas.'), ('la. Ca.', 'Ry. & Can. Cas.'), ('lail. Cas.', 'Ry. & Can. Cas.'),
  ('lailw. C.', 'Ry. & Can. Cas.'), ('lailw. Cas.', 'Ry. & Can. Cas.'), ('ltailw. Cas.', 'Ry. & Can. Cas.'), ('Rail. Cases', 'Ry. & Can. Cas.'),
  ('Railv. C.', 'Ry. & Can. Cas.'), ('Railv. Cas.', 'Ry. & Can. Cas.'), ('Railw. Cases', 'Ry. & Can. Cas.'), ('Railw. Cns.', 'Ry. & Can. Cas.'),
  ('R. Ca.', 'Ry. & Can. Cas.'), ('Rnilw. Cas.', 'Ry. & Can. Cas.'), ('Ry. Ca.', 'Ry. & Can. Cas.'),
  ('New B.', 'Bos & Pul'), ('New I.', 'Bos & Pul'), ('New lep.', 'Bos & Pul'),
  ('Ch', 'L.R. Ch. App.'), ('Ilack', 'Black W'), ('llack', 'Black W'), ('CD.', 'L.R.Ch.'), ('Bankr. Beg.', 'N.B.R.')
) AS v(spelling, fallback)
WHERE w.reporter_found = v.spelling AND w.fallback_standard = v.fallback;

-- 4.
UPDATE legalhist.whitelist SET junk = false, reporter_standard = 'Wentw.', junk_kind = NULL
WHERE junk AND reporter_found IN ('Ient.', 'IWent.', 'Went. PL', 'WVent.', 'WVentw.');
UPDATE legalhist.whitelist SET reporter_standard = 'I.C.C. Rep.'
WHERE reporter_standard = 'Ir. C.L.R.' AND reporter_found IN ('I. C. L. B.', 'I. C. L. I.');
UPDATE legalhist.whitelist SET reporter_standard = 'Ir. Eq. Rep.'
WHERE reporter_standard = 'Ir. C.L.R.' AND reporter_found IN ('Ir. B. C. L.', 'Ir. C. L. B.', 'Ir. C. L. I.', 'Ir. C. L. t.', 'Tr. C. L.');
UPDATE legalhist.whitelist SET reporter_standard = 'Cox'
WHERE reporter_standard = 'Cox C.C.' AND reporter_found IN ('Cox. C. C.', 'Cox Cr.');
UPDATE legalhist.whitelist SET reporter_standard = 'Ky.'
WHERE reporter_standard = 'Ky. L. Rptr.'
  AND reporter_found IN ('Kv. L.', 'Ky. Law', 'Ky. Law,', 'Ky. Law R.', 'Ky. Law. Rep.', 'Ky. L. Itep.', 'Ky. L Rep.', 'Ky. L. Rep.,');
UPDATE legalhist.whitelist SET reporter_standard = 'Met.'
WHERE reporter_standard = 'Met. (Ky.)'
  AND reporter_found IN ('Alet. (Ky.)', 'let. (Ky.)', 'lMet. (Ky.)', 'Mctc. (Ky.)', 'Metcalfe (Ky.)', 'Metcalf (Ky.)',
                         'Metcalf, Ky.', 'Metc. Ky.', 'Mete. (Ky.)', 'Mete. Ky.', 'Met. (IKy.)', 'Met. (Kv.)', 'Met. Kv.',
                         'Met. Ky.', 'Met. Ky. Rep.', 'Meto. (Ky.)', 'MIetc. (Ky.)', 'MIet. (Ky.)', 'Mote. (Ky.)', 'Mot. Ky.');
UPDATE legalhist.whitelist SET reporter_standard = 'Brownl'
WHERE reporter_standard = 'Br & Gold'
  AND reporter_found IN ('BrownL', 'Brownl. & Gold.', 'Brownlow', 'Browul.');

-- 3.
DELETE FROM legalhist.whitelist
WHERE reporter_standard = 'A.B.R.' AND fallback_standard = 'N.B.R.' AND reporter_found IN ('B. R', 'Bankr. Reg.');
DELETE FROM legalhist.whitelist w
USING (VALUES
  ('Weekly Notes', 'W.N.C.'), ('Gilb.', 'Gilb Rep'), ('Bridg.', 'Bridg O'), ('Forrester', 'Cas T Talbot'),
  ('Dru. & W.', 'Dru. & War.'), ('Ir. Law R.', 'L.R.Ir.')
) AS v(reporter_found, reporter_standard)
WHERE w.reporter_found = v.reporter_found AND w.reporter_standard = v.reporter_standard;
UPDATE legalhist.whitelist SET junk = true, reporter_standard = NULL
WHERE reporter_found = 'W. N.' AND reporter_standard = 'W.N.C.';
UPDATE legalhist.reporters SET year_start = 1875 WHERE reporter_standard = 'L.R.P.D.' AND year_start = 1865;
UPDATE legalhist.whitelist SET junk = true, reporter_standard = NULL, fallback_standard = NULL
WHERE reporter_found = 'P. & D.' AND reporter_standard = 'L.R.P.D.';

-- 2.
UPDATE legalhist.whitelist SET junk = true, reporter_standard = NULL
WHERE reporter_found = 'E. & Y.' AND reporter_standard = 'E. & Y.';
UPDATE legalhist.whitelist SET junk = true, reporter_standard = NULL
WHERE reporter_found = 'Ann. Cas.' AND reporter_standard = 'Ann. Cas.';
DELETE FROM legalhist.whitelist w
USING (VALUES
  ('Add. Ec.', 'Add'), ('Curt. Ec.', 'Curt'), ('Moo. P. C. C., N. S.', 'Moo PC NS'),
  ('Cox Crim. Cas.', 'Cox C.C.'), ('Cox Cr. C.', 'Cox C.C.'), ('Ir. Corn. Law Rep.', 'Ir. C.L.R.')
) AS v(reporter_found, reporter_standard)
WHERE w.reporter_found = v.reporter_found AND w.reporter_standard = v.reporter_standard;
DELETE FROM legalhist.whitelist
WHERE reporter_standard IN (
  'Ann. Cas.', 'Am. & Eng. R. Cas.', 'E. & Y.', 'Dunlop', 'Am. & Eng. Corp. Cas.', 'Cal. I.A.C. Dec.', 'Ry. & Corp. L.J.',
  'Con. & L.', 'L.J.P.', 'N.Y. St. Dep. Rep.', 'Cr. & Dix C.C.', 'Holmes', 'Ont. L.R.', 'Sh. Ct. Rep.', 'City H. Rec.',
  'Ry. & Can. Tr. Cas.', 'New Eng. Rep.', 'Ir. R. C.L.', 'Luz. L. Reg.', 'Woolw.', 'L.R. Sc. & Div.', 'Am. R.R. & Corp. Rep.',
  'Buck', 'Montg.', 'Tyr. & G.', 'N.Y. Ann. Cas.', 'Grant Ch. (U.C.)', 'Dec. Com. Pat.', 'D.L.R.', 'Newb. Adm.', 'Deady',
  'Ohio S. & C.P. Dec.', 'Ban. & A.', 'Vict. L.R.', 'Abb. Adm.');

-- 1. A reporter that has stubs by now cannot be deleted (stub_cases refers to
--    it): rebuild the registry without its spellings first (make db-stubs).
DELETE FROM legalhist.reporters
WHERE reporter_standard IN (
  'Ann. Cas.', 'Am. & Eng. R. Cas.', 'E. & Y.', 'Dunlop', 'Am. & Eng. Corp. Cas.', 'Cal. I.A.C. Dec.', 'Ry. & Corp. L.J.',
  'Con. & L.', 'L.J.P.', 'N.Y. St. Dep. Rep.', 'Cr. & Dix C.C.', 'Holmes', 'Ont. L.R.', 'Sh. Ct. Rep.', 'City H. Rec.',
  'Ry. & Can. Tr. Cas.', 'New Eng. Rep.', 'Ir. R. C.L.', 'Luz. L. Reg.', 'Woolw.', 'L.R. Sc. & Div.', 'Am. R.R. & Corp. Rep.',
  'Buck', 'Montg.', 'Tyr. & G.', 'N.Y. Ann. Cas.', 'Grant Ch. (U.C.)', 'Dec. Com. Pat.', 'D.L.R.', 'Newb. Adm.', 'Deady',
  'Ohio S. & C.P. Dec.', 'Ban. & A.', 'Vict. L.R.', 'Abb. Adm.');
