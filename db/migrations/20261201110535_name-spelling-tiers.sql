-- migrate:up
SET ROLE = law_admin;

-- Admit the tiers for a citation linked by its printed case name when nothing
-- reads its reporter spelling (issue #506, decided on #503).
--
-- 4.3 million reporter spellings the linkers skip occur fewer than twenty
-- times each: "Kmn." for "Kan.", "Huumph." for "Humph.". No whitelist can
-- list them. The linkers now try such a spelling as each reporter it is near
-- (a listed spelling that differs only in case, in letters the OCR confuses,
-- or by one edit; or a title it abbreviates), and link the citation when,
-- under exactly one of them, a case begins on the cited page and its recorded
-- name agrees with the printed one in both parties. The links are recorded as
-- cap_name_spelling and er_name_spelling, so they can be counted, checked and
-- taken out apart from the rest.
--
-- Both chk_citation_links_match_tier constraints are replaced with the list
-- of 20261201014306 plus the two tiers. The list also admits cap_name_volume
-- and er_name_volume, the tiers of issue #249, whose migration
-- (20261201020808) is in another pull request: either may be applied first,
-- and whichever is applied second must not shut out the other's tiers. No row
-- is rewritten. Replacing each CHECK scans its table once.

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
      'cap_name_volume',            -- #249: the case of the printed name on the cited page of another volume
      'cap_name_spelling',          -- #506: a spelling nothing reads, linked by the printed name
      'cap_freelaw',              -- freelaw.cite_to_cap, under the normalized cite
      'cap_alt_spelling',         -- cap.citations, under a reporters_abbreviations alternate
      'cap_freelaw_alt_spelling', -- freelaw.cite_to_cap, under an alternate
      'code_direct',              -- legalhist.code_reporter, under the cleaned cite
      'er_direct',
      'er_shared_name',           -- #323
      'er_name_pin',              -- #323
      'er_name_page',             -- #323
      'er_name_volume',             -- #249
      'er_name_spelling',           -- #506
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
      'cap_name_volume',
      'cap_name_spelling',
      'cap_freelaw',
      'cap_alt_spelling',
      'cap_freelaw_alt_spelling',
      'code_direct',
      'er_direct',
      'er_shared_name',
      'er_name_pin',
      'er_name_page',
      'er_name_volume',
      'er_name_spelling',
      'stub_direct'
    )
  );

-- migrate:down
SET ROLE = law_admin;

-- The rows that carry the two tiers go back to what the linker wrote before:
-- a spelling nothing reads is skipped. Then the constraints are narrowed.
UPDATE moml_citations.citation_links
SET status = 'skipped_not_whitelisted', match_tier = NULL, cap_case_id = NULL, er_case_id = NULL,
    cite_cleaned = NULL, cite_normalized = NULL, cite_linked = NULL, name_check = NULL
WHERE match_tier IN ('cap_name_spelling', 'er_name_spelling');

UPDATE opinion_citations.citation_links
SET status = 'skipped_not_whitelisted', match_tier = NULL, cap_case_id = NULL, er_case_id = NULL,
    cite_cleaned = NULL, cite_normalized = NULL, cite_linked = NULL, name_check = NULL
WHERE match_tier IN ('cap_name_spelling', 'er_name_spelling');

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
      'cap_name_volume',            -- #249: the case of the printed name on the cited page of another volume
      'cap_freelaw',              -- freelaw.cite_to_cap, under the normalized cite
      'cap_alt_spelling',         -- cap.citations, under a reporters_abbreviations alternate
      'cap_freelaw_alt_spelling', -- freelaw.cite_to_cap, under an alternate
      'code_direct',              -- legalhist.code_reporter, under the cleaned cite
      'er_direct',
      'er_shared_name',           -- #323
      'er_name_pin',              -- #323
      'er_name_page',             -- #323
      'er_name_volume',             -- #249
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
      'cap_name_volume',
      'cap_freelaw',
      'cap_alt_spelling',
      'cap_freelaw_alt_spelling',
      'code_direct',
      'er_direct',
      'er_shared_name',
      'er_name_pin',
      'er_name_page',
      'er_name_volume',
      'stub_direct'
    )
  );
