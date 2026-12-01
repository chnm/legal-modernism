-- migrate:up
SET ROLE = law_admin;

-- Why a spelling is junk (issue #503, part of #407).
--
-- legalhist.whitelist marks a spelling the linker should skip with junk =
-- true and says no more, so "Bl. Com." (a treatise citing a treatise),
-- "Harv. L. Rev.", "supra, p." and "proof of" are all one thing. The next
-- migration seeds several thousand junk rows and knows what each is; this
-- column keeps that.
--
-- It is optional. NULL means nobody has said, which is what every row is
-- until that migration fills what its rules can read, and what a junk row may
-- stay. Nothing in the linker reads it: a junk row is skipped whatever its
-- kind.
--
--   treatise    a treatise, abridgment, digest, institute or encyclopedia
--   periodical  a law review or magazine that does not report cases
--   crossref    a pointer within the book or to the last citation: supra,
--               ante, p., sect., note, ibid.
--   date        a month, a term, a year
--   noise       prose, an index entry, a party's name, a sum of money
--   fragment    one letter or none: what is left of a spelling the OCR broke
--
-- A statute is not junk: it has a row in legalhist.reporters of type
-- 'statute', and its citations are skipped_statute.
ALTER TABLE legalhist.whitelist
  ADD COLUMN IF NOT EXISTS junk_kind text;

COMMENT ON COLUMN legalhist.whitelist.junk_kind IS 'What a junk spelling is, where that is known: treatise, periodical, crossref, date, noise or fragment. NULL on a spelling that is not junk, and on a junk spelling nobody has classified.';

ALTER TABLE legalhist.whitelist
  DROP CONSTRAINT IF EXISTS chk_whitelist_junk_kind;
ALTER TABLE legalhist.whitelist
  ADD CONSTRAINT chk_whitelist_junk_kind CHECK (
    junk_kind IS NULL
    OR junk AND junk_kind IN ('treatise', 'periodical', 'crossref', 'date', 'noise', 'fragment')
  );

-- migrate:down
SET ROLE = law_admin;

ALTER TABLE legalhist.whitelist
  DROP CONSTRAINT IF EXISTS chk_whitelist_junk_kind;
ALTER TABLE legalhist.whitelist
  DROP COLUMN IF EXISTS junk_kind;
