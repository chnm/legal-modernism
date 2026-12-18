-- migrate:up
SET ROLE = law_admin;

-- Admit the tiers for a case found by its printed name on the cited page of
-- another volume of the reporter (issue #249).
--
-- When the cited volume has no case of the printed name (issue #323), the
-- linkers now look through the reporter's other volumes for a case of that
-- name that begins on the cited page. That is the citation whose volume was
-- misprinted or misread ("54 Conn. 117" for 84 Conn. 117, "09 Pa. St. 471"
-- for 69) or left out ("Cowp. 469"). The page and both parties must agree,
-- and only one case may do so. The links are recorded as cap_name_volume and
-- er_name_volume.
--
-- Measured on the pages Claude read (issue #479): 27 such links on the 1,050
-- random pages and 263 in Stephen on Pleading, of which Claude disagrees with
-- one.
--
-- Both chk_citation_links_match_tier constraints are replaced with the list
-- of 20261201014306 plus the two tiers; nothing else changes, and no row is
-- rewritten. Replacing each CHECK scans its table once.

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
      'cap_name_volume',          -- #249: the case of the printed name on the cited page of another volume
      'cap_freelaw',              -- freelaw.cite_to_cap, under the normalized cite
      'cap_alt_spelling',         -- cap.citations, under a reporters_abbreviations alternate
      'cap_freelaw_alt_spelling', -- freelaw.cite_to_cap, under an alternate
      'code_direct',              -- legalhist.code_reporter, under the cleaned cite
      'er_direct',
      'er_shared_name',           -- #323
      'er_name_pin',              -- #323
      'er_name_page',             -- #323
      'er_name_volume',           -- #249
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

-- migrate:down
SET ROLE = law_admin;

-- The rows that carry the two tiers become the misses they were before, and
-- the constraints go back to the list of 20261201014306.
UPDATE moml_citations.citation_links
SET status = 'no_match',
    match_tier = CASE WHEN match_tier = 'cap_name_volume' THEN 'us_page_absent' ELSE 'uk_page_absent' END,
    cap_case_id = NULL, er_case_id = NULL, cite_linked = NULL, name_check = NULL
WHERE match_tier IN ('cap_name_volume', 'er_name_volume');

UPDATE opinion_citations.citation_links
SET status = 'no_match',
    match_tier = CASE WHEN match_tier = 'cap_name_volume' THEN 'us_page_absent' ELSE 'uk_page_absent' END,
    cap_case_id = NULL, er_case_id = NULL, cite_linked = NULL, name_check = NULL
WHERE match_tier IN ('cap_name_volume', 'er_name_volume');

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
