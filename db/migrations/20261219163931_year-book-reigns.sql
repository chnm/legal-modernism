-- migrate:up
SET ROLE = law_admin;

-- The year books of every reign, and the spellings the detector records them
-- under (issue #526).
--
-- A year-book case is cited by regnal year, reign and folio, "10 Hen. 6, 7",
-- and keyed "{regnal year} Y.B. {reign} {folio}", `10 Y.B. Hen. VI 7`, under
-- a row of legalhist.reporters for the reign's year books. Issue #459 added
-- the rows for the six reigns Stephen on Pleading cites. The detector now
-- rewrites such a citation before it detects (NormalizeYearBooks in
-- go/citations/yearbooks.go), so that the spelling it records is the
-- reporter's own, `Y.B. Hen. VI`. This adds the rows of the other six reigns
-- the printed year books cover, and lists all twelve spellings.
--
-- No source holds the year books, so a citation links to a stub when the
-- registry has one, and is otherwise no_match at uk_reporter_absent until
-- `make db-stubs` gives its string a stub.

-- 1. The reigns that had no row. Henry III has no year books.
INSERT INTO legalhist.reporters (reporter_standard, reporter_title, level, jurisdiction, year_start, year_end, single_vol, type)
VALUES
  ('Y.B. Edw. I',    'Year Books of Edward I',    'national', 'uk:mc', 1272, 1307, false, 'specialized'),
  ('Y.B. Ric. II',   'Year Books of Richard II',  'national', 'uk:mc', 1377, 1399, false, 'specialized'),
  ('Y.B. Hen. V',    'Year Books of Henry V',     'national', 'uk:mc', 1413, 1422, false, 'specialized'),
  ('Y.B. Edw. V',    'Year Books of Edward V',    'national', 'uk:mc', 1483, 1483, false, 'specialized'),
  ('Y.B. Ric. III',  'Year Books of Richard III', 'national', 'uk:mc', 1483, 1485, false, 'specialized'),
  ('Y.B. Hen. VIII', 'Year Books of Henry VIII',  'national', 'uk:mc', 1509, 1547, false, 'specialized')
ON CONFLICT (reporter_standard) DO NOTHING;

-- 2. The spellings: each reporter's own, which is what the rewrite writes.
INSERT INTO legalhist.whitelist (reporter_found, reporter_standard, junk)
SELECT r.reporter_standard, r.reporter_standard, false
FROM legalhist.reporters r
WHERE r.reporter_standard IN (
  'Y.B. Edw. I', 'Y.B. Edw. II', 'Y.B. Edw. III', 'Y.B. Ric. II', 'Y.B. Hen. IV', 'Y.B. Hen. V',
  'Y.B. Hen. VI', 'Y.B. Edw. IV', 'Y.B. Edw. V', 'Y.B. Ric. III', 'Y.B. Hen. VII', 'Y.B. Hen. VIII')
ON CONFLICT (reporter_found) DO NOTHING;

-- migrate:down
SET ROLE = law_admin;

DELETE FROM legalhist.whitelist
WHERE reporter_found IN (
  'Y.B. Edw. I', 'Y.B. Edw. II', 'Y.B. Edw. III', 'Y.B. Ric. II', 'Y.B. Hen. IV', 'Y.B. Hen. V',
  'Y.B. Hen. VI', 'Y.B. Edw. IV', 'Y.B. Edw. V', 'Y.B. Ric. III', 'Y.B. Hen. VII', 'Y.B. Hen. VIII');

-- The stubs `make db-stubs` has minted for the six reigns added here go with
-- their reporters. The registry is derived, and the script rebuilds it.
DELETE FROM legalhist.stub_cases
WHERE reporter_standard IN ('Y.B. Edw. I', 'Y.B. Ric. II', 'Y.B. Hen. V', 'Y.B. Edw. V', 'Y.B. Ric. III', 'Y.B. Hen. VIII');

DELETE FROM legalhist.reporters
WHERE reporter_standard IN ('Y.B. Edw. I', 'Y.B. Ric. II', 'Y.B. Hen. V', 'Y.B. Edw. V', 'Y.B. Ric. III', 'Y.B. Hen. VIII');
