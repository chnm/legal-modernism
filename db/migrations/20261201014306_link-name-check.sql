-- migrate:up
SET ROLE = law_admin;

-- Let the linkers use the case name printed before a citation (issue #323).
--
-- The detectors record that name as citations_unlinked.case_name (issue
-- #387). The linkers now compare it with the recorded name of a case before
-- linking to it, and look for the case of the printed name in the cited
-- volume when the cited page settles nothing. Two things change in the
-- ledgers, in both of them, since one cascade writes both:
--
--   1. citation_links.name_check records how the printed name compared with
--      the linked case's recorded name: 'full' (both printed parties are in
--      it), 'single' (the printed name has one party, and it is in it),
--      'partial' (one printed party of two is in it) or 'mismatch' (none is).
--      NULL when there was nothing to compare: no printed name, no recorded
--      name, a printed name inherited from the citation before that does not
--      agree, or a link to a stub or the code reporter, which have no names.
--      'mismatch' appears only on a no_match row: a case found at the cite
--      under another name is refused (the *_name_mismatch tiers).
--
--   2. chk_citation_links_match_tier admits the tiers the cascade now writes:
--        cap_shared_name, er_shared_name: a cite several cases share, linked
--          to the one of the printed name;
--        cap_name_pin, er_name_pin: the case of the printed name that begins
--          before the cited page of the cited volume, a pin cite;
--        cap_name_page, er_name_page: the case of the printed name that
--          begins after the cited page, a page misprinted or misread;
--        us_name_mismatch, uk_name_mismatch (no_match): the case that begins
--          at the cite has another name, and no case of the printed name is
--          in the volume.
--      The Go constants (go/citations/linker.go) are the other copy of this
--      list; go/citations/linker_tier_constraint_test.go checks every
--      constant against the migrations.
--
-- Measured on the pages Claude read (issue #479), 1,050 random pages and the
-- editions of Stephen on Pleading: the share of the cases Claude linked that
-- the pipeline also links rose from 46.6% to 53.4% on the random pages and
-- from 34.2% to 53.9% in Stephen, and the share of the pipeline's links to a
-- source that Claude agrees with from 92.5% to 96.5% and from 87.8% to 95.2%.
--
-- Nothing is rewritten here. The existing rows keep their tiers and a NULL
-- name_check until the next relink of each corpus
-- (`./scripts/pipeline.sh --from truncate-links`, and the same with
-- `--corpus cap`), which derives every row afresh. Adding the column is a
-- catalog change; replacing each CHECK scans its table once, about a minute
-- for the 54M rows of the MOML ledger.

ALTER TABLE moml_citations.citation_links ADD COLUMN IF NOT EXISTS name_check text;
ALTER TABLE opinion_citations.citation_links ADD COLUMN IF NOT EXISTS name_check text;

COMMENT ON COLUMN moml_citations.citation_links.name_check IS
  'How the case name printed before the citation (citations_unlinked.case_name) compared with the recorded name of the case linked or refused: full, single, partial or mismatch; NULL when there was nothing to compare (issue #323)';
COMMENT ON COLUMN opinion_citations.citation_links.name_check IS
  'How the case name printed before the citation (citations_unlinked.case_name) compared with the recorded name of the case linked or refused: full, single, partial or mismatch; NULL when there was nothing to compare (issue #323)';

ALTER TABLE moml_citations.citation_links
  DROP CONSTRAINT IF EXISTS chk_citation_links_name_check;
ALTER TABLE moml_citations.citation_links
  ADD CONSTRAINT chk_citation_links_name_check CHECK (
    name_check IS NULL OR name_check IN ('full', 'single', 'partial', 'mismatch')
  );
ALTER TABLE opinion_citations.citation_links
  DROP CONSTRAINT IF EXISTS chk_citation_links_name_check;
ALTER TABLE opinion_citations.citation_links
  ADD CONSTRAINT chk_citation_links_name_check CHECK (
    name_check IS NULL OR name_check IN ('full', 'single', 'partial', 'mismatch')
  );

ALTER TABLE moml_citations.citation_links
  DROP CONSTRAINT IF EXISTS chk_citation_links_match_tier;
ALTER TABLE moml_citations.citation_links
  ADD CONSTRAINT chk_citation_links_match_tier CHECK (
    match_tier IS NULL OR match_tier IN (
      -- no_match, US route (CAP -> FreeLaw -> alternate spellings -> code reporter)
      'us_reporter_absent',       -- no probed reporter spelling appears in any US source
      'us_diffvols_missing',      -- renumbers in CAP, but no reporters_diffvols row for this volume
      'us_volume_absent',         -- reporter present, this volume never appears
      'us_volume_missing',        -- #261: reporter present, but the citation carries no volume
      'us_page_absent',           -- reporter and volume present, page is not a first-page cite
      'us_page_ambiguous',        -- #359: the cite belongs to two or more cases, none longest
      'us_anachronistic',         -- #319: every case found was decided after the citing document
      'us_name_mismatch',         -- #323: the case at the cite has another name, and none of the printed name is in the volume
      -- no_match, UK route (English Reports)
      'uk_reporter_absent',
      'uk_volume_absent',
      'uk_volume_missing',        -- #261
      'uk_page_absent',
      'uk_page_ambiguous',        -- #256
      'uk_anachronistic',         -- #319
      'uk_name_mismatch',         -- #323
      -- linked_*: which probe produced the link
      'cap_direct',               -- cap.citations, under the normalized cite
      'cap_shared_longest',       -- #359: a shared cap.citations cite, linked to the longest case
      'cap_shared_name',          -- #323: a shared cap.citations cite, linked to the case of the printed name
      'cap_name_pin',             -- #323: the case of the printed name beginning before the cited page
      'cap_name_page',            -- #323: the case of the printed name beginning after the cited page
      'cap_freelaw',              -- freelaw.cite_to_cap, under the normalized cite
      'cap_alt_spelling',         -- cap.citations, under a reporters_abbreviations alternate
      'cap_freelaw_alt_spelling', -- freelaw.cite_to_cap, under an alternate
      'code_direct',              -- legalhist.code_reporter, under the cleaned cite
      'er_direct',
      'er_shared_name',           -- #323
      'er_name_pin',              -- #323
      'er_name_page',             -- #323
      'stub_direct'               -- #248: legalhist.stub_cases, under the cleaned cite
    )
  );

ALTER TABLE opinion_citations.citation_links
  DROP CONSTRAINT IF EXISTS chk_citation_links_match_tier;
ALTER TABLE opinion_citations.citation_links
  ADD CONSTRAINT chk_citation_links_match_tier CHECK (
    match_tier IS NULL OR match_tier IN (
      'us_reporter_absent',
      'us_diffvols_missing',
      'us_volume_absent',
      'us_volume_missing',
      'us_page_absent',
      'us_page_ambiguous',
      'us_anachronistic',
      'us_name_mismatch',
      'uk_reporter_absent',
      'uk_volume_absent',
      'uk_volume_missing',
      'uk_page_absent',
      'uk_page_ambiguous',
      'uk_anachronistic',
      'uk_name_mismatch',
      'cap_direct',
      'cap_shared_longest',
      'cap_shared_name',
      'cap_name_pin',
      'cap_name_page',
      'cap_freelaw',
      'cap_alt_spelling',
      'cap_freelaw_alt_spelling',
      'code_direct',
      'er_direct',
      'er_shared_name',
      'er_name_pin',
      'er_name_page',
      'stub_direct'
    )
  );

-- migrate:down
SET ROLE = law_admin;

-- The rows that carry the new tiers are rewritten to the misses the previous
-- linker would have recorded for most of them, which is what lets the
-- narrower constraints apply: a link by name becomes a page miss (a shared
-- cite an ambiguous one), and a refused case a page miss too. The previous
-- linker linked the refused cases and picked the longest of some shared ones,
-- so this is not what it would have written for every row; a truncate and
-- relink with it (`./scripts/pipeline.sh --from truncate-links`, both
-- corpora) is.
UPDATE moml_citations.citation_links
SET status = 'no_match',
    match_tier = CASE
      WHEN match_tier = 'cap_shared_name' THEN 'us_page_ambiguous'
      WHEN match_tier = 'er_shared_name' THEN 'uk_page_ambiguous'
      WHEN match_tier IN ('cap_name_pin', 'cap_name_page', 'us_name_mismatch') THEN 'us_page_absent'
      ELSE 'uk_page_absent'
    END,
    cap_case_id = NULL,
    er_case_id = NULL,
    cite_linked = NULL
WHERE match_tier IN ('cap_shared_name', 'cap_name_pin', 'cap_name_page', 'us_name_mismatch',
                     'er_shared_name', 'er_name_pin', 'er_name_page', 'uk_name_mismatch');

UPDATE opinion_citations.citation_links
SET status = 'no_match',
    match_tier = CASE
      WHEN match_tier = 'cap_shared_name' THEN 'us_page_ambiguous'
      WHEN match_tier = 'er_shared_name' THEN 'uk_page_ambiguous'
      WHEN match_tier IN ('cap_name_pin', 'cap_name_page', 'us_name_mismatch') THEN 'us_page_absent'
      ELSE 'uk_page_absent'
    END,
    cap_case_id = NULL,
    er_case_id = NULL,
    cite_linked = NULL
WHERE match_tier IN ('cap_shared_name', 'cap_name_pin', 'cap_name_page', 'us_name_mismatch',
                     'er_shared_name', 'er_name_pin', 'er_name_page', 'uk_name_mismatch');

ALTER TABLE moml_citations.citation_links
  DROP CONSTRAINT IF EXISTS chk_citation_links_match_tier;
ALTER TABLE moml_citations.citation_links
  ADD CONSTRAINT chk_citation_links_match_tier CHECK (
    match_tier IS NULL OR match_tier IN (
      'us_reporter_absent',
      'us_diffvols_missing',
      'us_volume_absent',
      'us_volume_missing',
      'us_page_absent',
      'us_page_ambiguous',
      'us_anachronistic',
      'uk_reporter_absent',
      'uk_volume_absent',
      'uk_volume_missing',
      'uk_page_absent',
      'uk_page_ambiguous',
      'uk_anachronistic',
      'cap_direct',
      'cap_shared_longest',
      'cap_freelaw',
      'cap_alt_spelling',
      'cap_freelaw_alt_spelling',
      'code_direct',
      'er_direct',
      'stub_direct'
    )
  );

ALTER TABLE opinion_citations.citation_links
  DROP CONSTRAINT IF EXISTS chk_citation_links_match_tier;
ALTER TABLE opinion_citations.citation_links
  ADD CONSTRAINT chk_citation_links_match_tier CHECK (
    match_tier IS NULL OR match_tier IN (
      'us_reporter_absent',
      'us_diffvols_missing',
      'us_volume_absent',
      'us_volume_missing',
      'us_page_absent',
      'us_page_ambiguous',
      'us_anachronistic',
      'uk_reporter_absent',
      'uk_volume_absent',
      'uk_volume_missing',
      'uk_page_absent',
      'uk_page_ambiguous',
      'uk_anachronistic',
      'cap_direct',
      'cap_shared_longest',
      'cap_freelaw',
      'cap_alt_spelling',
      'cap_freelaw_alt_spelling',
      'code_direct',
      'er_direct',
      'stub_direct'
    )
  );

ALTER TABLE moml_citations.citation_links
  DROP CONSTRAINT IF EXISTS chk_citation_links_name_check;
ALTER TABLE opinion_citations.citation_links
  DROP CONSTRAINT IF EXISTS chk_citation_links_name_check;
ALTER TABLE moml_citations.citation_links DROP COLUMN IF EXISTS name_check;
ALTER TABLE opinion_citations.citation_links DROP COLUMN IF EXISTS name_check;
