-- migrate:up
SET ROLE = law_admin;

-- Read bare `Dowl.` as Dowling's Practice Cases, not Dow's Parliamentary Cases
-- (issue #479).
--
-- The whitelist read `Dowl.`, `DowL` and `Dowl. P. C.` as `Dow PC`, Dow's six
-- volumes of House of Lords cases (1812-1818), which the English Reports hold.
-- They are Dowling's nine volumes of Practice Cases (1830-1841), `Dowl.`, which
-- no source holds and the stub registry does:
--
--   - 70,285 citations in the treatises are spelled one of the three ways, and
--     97% of them miss: 20,551 (29%) cite a volume above 6, which Dow does not
--     have, and 47,584 a page of Dow at which no case begins. All but 33 are in
--     books of 1830 or later.
--   - Claude's readers of Stephen on Pleading and of the random sample of pages
--     (moml_citations.llm_links) read `Dowl.` 451 times and never as Dow: 141
--     times as a stub of Dowling, 305 as the same case in a report the English
--     Reports hold, 5 unlinked.
--
-- Dow stays as the second reading. The linker reads a spelling as its second
-- reading when the first is of a reporter that began after the citing book was
-- published (issue #461), so `Dowl.` in a book before 1830 is still Dow; and
-- when the case name printed with the citation is the name of the case Dow has
-- at that volume and page (issue #323).
--
-- `Dowl. Rep.` (987 citations) is left as Dow: only 17 of its citations cite a
-- volume above 6, so it is not plainly the same reporter.
--
-- This reading was not put to the project's legal historian; it rests on the
-- counts above.

UPDATE legalhist.whitelist
SET reporter_standard = 'Dowl.', fallback_standard = 'Dow PC'
WHERE reporter_found IN ('Dowl.', 'DowL', 'Dowl. P. C.')
  AND reporter_standard = 'Dow PC' AND NOT junk;

-- migrate:down
SET ROLE = law_admin;

UPDATE legalhist.whitelist
SET reporter_standard = 'Dow PC', fallback_standard = NULL
WHERE reporter_found IN ('Dowl.', 'DowL', 'Dowl. P. C.')
  AND reporter_standard = 'Dowl.' AND fallback_standard = 'Dow PC';
