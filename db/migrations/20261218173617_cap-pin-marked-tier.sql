-- migrate:up
SET ROLE = law_admin;

-- Admit the tier for a pin cite linked on the citation's own words (issue
-- #522).
--
-- A citation to a page inside a case is not linked by its page: page-range
-- matching did that once and most of its links were wrong (issue #393). Some
-- citations say that they are pin cites. Missouri's opinions cite a case
-- already cited as "223 Mo. l. c. 501" (loco citato), 20,000 times; others
-- write "144 N. Y., at page 688" or "57 Ohio St., page 1097". The detector
-- records the words with the reporter, and the linkers now link such a
-- citation to the case of the cited volume that holds the page, when exactly
-- one does and the printed name, if there is one, does not differ from its
-- name. The links are recorded as cap_pin_marked, so they can be counted,
-- checked and taken out apart from the rest. A pin cite whose printed name
-- agrees with the name of the case holding the page is linked too, as
-- cap_name_pin, which already exists.
--
-- Both chk_citation_links_match_tier constraints are replaced with the list
-- of 20261201110535 plus the tier. No row is rewritten. Replacing each CHECK
-- scans its table once.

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
      'cap_pin_marked',             -- #522: a pin cite that says so, linked to the one case holding the page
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
      'cap_pin_marked',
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

-- The rows that carry the tier go back to what the linker wrote before: a
-- page no case begins on. Then the constraints are narrowed.
UPDATE moml_citations.citation_links
SET status = 'no_match', match_tier = 'us_page_absent', cap_case_id = NULL, cite_linked = NULL, name_check = NULL
WHERE match_tier = 'cap_pin_marked';

UPDATE opinion_citations.citation_links
SET status = 'no_match', match_tier = 'us_page_absent', cap_case_id = NULL, cite_linked = NULL, name_check = NULL
WHERE match_tier = 'cap_pin_marked';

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
