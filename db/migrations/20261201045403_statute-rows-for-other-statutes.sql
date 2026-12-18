-- migrate:up
SET ROLE = law_admin;

-- Statute rows for statutes cited other than by regnal year (issue #503, part
-- of #407).
--
-- Migration 20260905120000 gave the regnal-year statutes a place to go, one
-- legalhist.reporters row of type 'statute' for each monarch, so that "13
-- Eliz. c. 5" is skipped_statute and not junk. Every other statute stayed
-- junk: "12 Stat. at L. 657", "Rev. St. c. 113", "s. 51 of the Companies Act,
-- 1862" (which the detector reads as volume 51, reporter "of the Companies
-- Act", page 1862). These three rows take them, so that skipped_statute means
-- a citation of a statute, however it is cited. The next migration moves the
-- spellings.
--
-- The rows are by the form of the citation, because that is all a spelling
-- shows. cite-linker reads the type and skips a statute row's citations
-- without probing; db/stub_cases.sql leaves statute rows out.
--
--   Stat. at L.  The Statutes at Large, by volume and page: "12 Stat. 657",
--                "26 Statutes at Large, 648".
--   Stat. U.S.   An American statute cited some other way: a revision, a
--                code, a constitution or a volume of session laws by chapter,
--                section or page ("Rev. St.", "Gen. St. c.", "Code", "Laws"),
--                or an act by its date ("of the Act of March").
--   Stat. Acts   A British statute by its short title ("of the Bankruptcy
--                Act"), and rules and orders made under one.
--
-- Which of the last two a spelling is rests on its wording: a revision, code
-- or dated act is taken as American, a short title as British. An act either
-- country could have passed ("of the Bankruptcy Act") is under Stat. Acts.
INSERT INTO legalhist.reporters
    (reporter_standard, reporter_title, level, jurisdiction, year_start, year_end, single_vol, type)
SELECT v.reporter_standard, v.reporter_title, v.level, v.jurisdiction, v.year_start, NULL, NULL, 'statute'
FROM (VALUES
    ('Stat. at L.', 'United States Statutes at Large, cited by volume and page', 'national', 'us:stat', 1789),
    ('Stat. U.S.', 'American statutes cited by the chapter, section or page of a revision, code, constitution or volume of session laws, or by the date of the act', 'mixed', 'us:stat', NULL),
    ('Stat. Acts', 'British statutes cited by short title, and rules and orders made under them', 'national', 'uk:stat', NULL)
) AS v(reporter_standard, reporter_title, level, jurisdiction, year_start)
WHERE NOT EXISTS (
    SELECT 1 FROM legalhist.reporters r WHERE r.reporter_standard = v.reporter_standard
);

-- migrate:down
SET ROLE = law_admin;

-- The whitelist's foreign key stops this while a spelling still points at one
-- of the rows, so the migration that moved the spellings is rolled back first.
DELETE FROM legalhist.reporters
 WHERE type = 'statute'
   AND reporter_standard IN ('Stat. at L.', 'Stat. U.S.', 'Stat. Acts');
