-- migrate:up
SET ROLE = law_admin;

-- The linkers make the stub registry themselves (issue #533). A citation with
-- a volume and a page whose reporter is in no source links to a stub, and the
-- linker writes the stub's row of legalhist.stub_cases before it saves the
-- link (go/linker/stubs.go, CorpusStore.SaveLinkResults). Until now the
-- registry was built by db/stub_cases.sql from the misses of a first linker
-- pass, keeping the cite strings cited five times or more, and a second pass
-- linked to it; because both corpora share the registry, a rebuild for one
-- left the other's links stale until it was relinked too.
--
-- A stub is still a string cited five times or more. No citation can know
-- that as it is linked, so the link the linker writes is provisional, and
-- db/stub_cases.sql (make db-stubs) settles it once both corpora are linked:
-- it counts each stub's citations and sets the links to a stub cited fewer
-- than five times back to no_match. citation_links.stub_candidate, added
-- here to both ledgers, is what lets it do that in either direction. The
-- linker records in it the stub it made for the citation, and the column
-- stays when the link is taken back, so a later run that brings the string
-- to five citations finds the rows to link again. Nothing is deleted from the
-- registry for being cited seldom; it holds every string the linker made a
-- stub for.
--
-- Adding the column rewrites nothing. The index is built over a column that
-- is NULL in every row, so it is empty, but building it reads the table once:
-- about a minute for the 56M rows of moml_citations.citation_links, during
-- which the table cannot be written.
--
-- The data step is a relink of both corpora, which scripts/pipeline.sh
-- --from truncate-links does in one run. The linker of this branch cannot
-- run before this migration, since it writes the column. Until the relink,
-- the links already made have no candidate; make db-stubs counts them with
-- the rest and leaves them as they are.

ALTER TABLE moml_citations.citation_links ADD COLUMN IF NOT EXISTS stub_candidate text;
ALTER TABLE opinion_citations.citation_links ADD COLUMN IF NOT EXISTS stub_candidate text;

CREATE INDEX IF NOT EXISTS idx_citation_links_stub_candidate
  ON moml_citations.citation_links (stub_candidate) WHERE stub_candidate IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_citation_links_stub_candidate
  ON opinion_citations.citation_links (stub_candidate) WHERE stub_candidate IS NOT NULL;

COMMENT ON COLUMN moml_citations.citation_links.stub_candidate IS
  'The stub the linker made for this citation, a cite of legalhist.stub_cases, set when the citation''s reporter is in no source (issue #533). The link it comes with is provisional: make db-stubs counts the citations of each candidate in both corpora and sets the rows of one cited fewer than five times to no_match at reporter_absent, with stub_cite NULL, and sets them back to linked_stub when the count reaches five. So stub_cite says what the citation is linked to and stub_candidate what it would be linked to. NULL for every other row, a link to an identified stub included.';
COMMENT ON COLUMN opinion_citations.citation_links.stub_candidate IS
  'The stub the linker made for this citation, a cite of legalhist.stub_cases, set when the citation''s reporter is in no source (issue #533). The link it comes with is provisional: make db-stubs counts the citations of each candidate in both corpora and sets the rows of one cited fewer than five times to no_match at reporter_absent, with stub_cite NULL, and sets them back to linked_stub when the count reaches five. So stub_cite says what the citation is linked to and stub_candidate what it would be linked to. NULL for every other row, a link to an identified stub included.';

COMMENT ON TABLE legalhist.stub_cases IS
  'The registry of stub cases: cases no source holds, known only by their citation (issue #248). cite-linker and cite-linker-cap write it as they link (issue #533): for a citation with a volume and a page whose reporter is in no source (CAP, the FreeLaw crosswalk, the Code Reporter, the English Reports) the linker inserts the row of its cite string and links to it. A row therefore says only that the string was cited, once or many times, and most are cited once or twice. A stub case proper is a string cited five times or more in the two corpora together: make db-stubs takes the links to the rest back to no_match, so the stubs that count are the ones citation_links.stub_cite points at (moml_citations and opinion_citations both), and citation_links.stub_candidate points at the others. make db-stubs deletes a row neither column points at. A stub with a row in stub_case_metadata is a case someone identified: it is linked to however seldom it is cited, is never deleted, and can stand in for a case missing from a reporter a source does hold (issue #459).';

COMMENT ON COLUMN legalhist.stub_cases.cite IS
  'The key: "[{vol_year}] {volume} {reporter_standard} {page}", the cite_cleaned of the citations that link to it. citation_links.stub_cite and stub_candidate refer to it, without a foreign key.';
COMMENT ON COLUMN legalhist.stub_cases.vol_year IS
  'The citation year that keys a reporter cited by year (legalhist.reporters.cited_by_year_from), "[1905] 2 K.B. 1"; not the year decided. NULL for a reporter cited by volume.';
COMMENT ON COLUMN legalhist.stub_cases.volume IS
  'The volume cited; 1 for a single-volume reporter cited without one. NULL only for a citation by year alone.';
COMMENT ON COLUMN legalhist.stub_cases.created_at IS
  'When the stub was first made. A relink leaves an existing row as it is.';

COMMENT ON TABLE opinion_citations.citation_links IS
  'What each citation in citations_unlinked linked to, written by cite-linker-cap: the twin of moml_citations.citation_links, with the same columns, statuses and tiers. A self-citation, cap_case_id = citations_unlinked.cap_case (an opinion citing its own case, as by a parallel cite), is kept and not refused: the anachronism gate admits the same year. A link to a stub (linked_stub) points at legalhist.stub_cases, which this corpus''s linker and the treatises'' both write (issue #533), and stands only while the stub is cited five times or more in the two corpora together (stub_candidate).';

-- migrate:down
SET ROLE = law_admin;

-- A row whose link was taken back keeps nothing of its stub once the column
-- goes; relink with the previous linker (TRUNCATE the two citation_links and
-- run it) to have the ledgers as they were.
DROP INDEX IF EXISTS moml_citations.idx_citation_links_stub_candidate;
DROP INDEX IF EXISTS opinion_citations.idx_citation_links_stub_candidate;
ALTER TABLE moml_citations.citation_links DROP COLUMN IF EXISTS stub_candidate;
ALTER TABLE opinion_citations.citation_links DROP COLUMN IF EXISTS stub_candidate;

COMMENT ON TABLE legalhist.stub_cases IS NULL;
COMMENT ON COLUMN legalhist.stub_cases.cite IS NULL;
COMMENT ON COLUMN legalhist.stub_cases.vol_year IS NULL;
COMMENT ON COLUMN legalhist.stub_cases.volume IS NULL;
COMMENT ON COLUMN legalhist.stub_cases.created_at IS NULL;

COMMENT ON TABLE opinion_citations.citation_links IS
  'What each citation in citations_unlinked linked to, written by cite-linker-cap: the twin of moml_citations.citation_links, with the same columns, statuses and tiers. A self-citation, cap_case_id = citations_unlinked.cap_case (an opinion citing its own case, as by a parallel cite), is kept and not refused: the anachronism gate admits the same year. Links to legalhist.stub_cases (linked_stub) point at a registry this corpus only reads and never feeds, so a MOML stubs rebuild can leave them stale until these links are rebuilt.';
