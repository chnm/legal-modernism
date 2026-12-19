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
-- Nothing in the schema changes: the linker inserts into the table as it is,
-- and db/stub_cases.sql (make db-stubs) now only prunes the stubs no link
-- points at. This migration brings the comments in line. The registry had
-- none, and the comment on opinion_citations.citation_links still said the
-- CAP corpus only read it.
--
-- The data step is a relink of both corpora, which scripts/pipeline.sh
-- --from truncate-links does in one run. Until then the registry holds the
-- stubs cited five times or more, as it did, and every stub link still
-- points at one.

COMMENT ON TABLE legalhist.stub_cases IS
  'The registry of stub cases: cases no source holds, known only by their citation (issue #248). cite-linker and cite-linker-cap write it as they link (issue #533): a citation with a volume and a page whose reporter is in no source (CAP, the FreeLaw crosswalk, the Code Reporter, the English Reports) links to the stub of its cite string, under status linked_stub, and the linker inserts the row first. A stub therefore says only that the string was cited, once or many times, and most are cited once or twice; count a stub''s links in citation_links (moml_citations and opinion_citations both) and read the ones cited often. make db-stubs deletes the stubs no link points at. A stub with a row in stub_case_metadata is a case someone identified, is never deleted, and can also stand in for a case missing from a reporter a source does hold (issue #459).';

COMMENT ON COLUMN legalhist.stub_cases.cite IS
  'The key: "[{vol_year}] {volume} {reporter_standard} {page}", the cite_cleaned of the citations that link to it. citation_links.stub_cite refers to it, without a foreign key.';
COMMENT ON COLUMN legalhist.stub_cases.vol_year IS
  'The citation year that keys a reporter cited by year (legalhist.reporters.cited_by_year_from), "[1905] 2 K.B. 1"; not the year decided. NULL for a reporter cited by volume.';
COMMENT ON COLUMN legalhist.stub_cases.volume IS
  'The volume cited; 1 for a single-volume reporter cited without one. NULL only for a citation by year alone.';
COMMENT ON COLUMN legalhist.stub_cases.created_at IS
  'When the stub was first made. A relink leaves an existing row as it is.';

COMMENT ON TABLE opinion_citations.citation_links IS
  'What each citation in citations_unlinked linked to, written by cite-linker-cap: the twin of moml_citations.citation_links, with the same columns, statuses and tiers. A self-citation, cap_case_id = citations_unlinked.cap_case (an opinion citing its own case, as by a parallel cite), is kept and not refused: the anachronism gate admits the same year. A link to a stub (linked_stub) points at legalhist.stub_cases, which this corpus''s linker and the treatises'' both write (issue #533).';

-- migrate:down
SET ROLE = law_admin;

COMMENT ON TABLE legalhist.stub_cases IS NULL;
COMMENT ON COLUMN legalhist.stub_cases.cite IS NULL;
COMMENT ON COLUMN legalhist.stub_cases.vol_year IS NULL;
COMMENT ON COLUMN legalhist.stub_cases.volume IS NULL;
COMMENT ON COLUMN legalhist.stub_cases.created_at IS NULL;

COMMENT ON TABLE opinion_citations.citation_links IS
  'What each citation in citations_unlinked linked to, written by cite-linker-cap: the twin of moml_citations.citation_links, with the same columns, statuses and tiers. A self-citation, cap_case_id = citations_unlinked.cap_case (an opinion citing its own case, as by a parallel cite), is kept and not refused: the anachronism gate admits the same year. Links to legalhist.stub_cases (linked_stub) point at a registry this corpus only reads and never feeds, so a MOML stubs rebuild can leave them stale until these links are rebuilt.';
