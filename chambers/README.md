# Chambers

Internal web app for browsing the citation data of the Legal Modernism project. Named after [judicial chambers](https://en.wikipedia.org/wiki/Chambers_(law)). It runs at chambers.legalmodernism.org.

Chambers shows the citations that the treatises of the *Making of Modern Law* make to reported cases, by the entities they connect:

- **Treatises.** A *work* (`moml.works`) is a treatise across all its editions, later editors' revisions, translations and derivatives included. A gloss, a book that presents itself as a separate work on another author's text, is a work of its own (`moml.works.gloss`), flagged on the works list and on its own and its editions' pages. An *edition* (`moml.editions`, keyed by `bibliographicid`) is one printing, in one or more *volumes* (`moml.volumes`, keyed by `psmid`), each of which is a sequence of scanned *pages* (`moml.page`, keyed by `psmid` and `pageid`). Only the editions in the treatise view (`moml.treatises`, US and UK) are listed and counted; a work is shown when at least one of its editions is in the view.
- **Cases.** A case is whatever a linked citation reached: a record in the Caselaw Access Project (`cap.cases`), the English Reports (`english_reports.cases`), the Code Reporter (`legalhist.code_reporter`), or a *stub case* (`legalhist.stub_cases`): a cite string in a reporter no source holds. The linkers make one for every such citation (issue #533), so a stub is a case when many editions cite it and may be a misprint when one does. Cases are addressed by source and id, `cap:6754004` or `stub:1 Ch. 1`.
- **Reporters.** The series of law reports the treatises cite (`legalhist.reporters`, keyed by `reporter_standard`). A reporter connects to cases only through citations: the spelling a treatise used is mapped to a standard by `legalhist.whitelist`, and the linker resolves the cite.
- **Citations.** A *citation* is one string the detector found on a page (`moml_citations.citations_unlinked`); its *link* (`moml_citations.citation_links`) is what the linker made of it: a status, a match tier, and at most one case. Aggregated, a citation is an edge from an edition to a case with a count (`moml_citations.edition_case_citations`, "this edition cites this case N times"), which is what the rankings and the top-cases tables are built from.

The Detecting & linking section also covers the second corpus the detector and linker run over, the opinions of the CAP cases decided by 1920 (issue #74): its ledger is `opinion_citations`, the twin of `moml_citations`, and its links between CAP cases are set against CAP's own citation graph (`cap_citations.citations`).

## Running

```bash
go run ./chambers/            # default port 4567
go run ./chambers/ --port 8080
make chambers                 # air, with live reload (chambers/.air.toml)
```

Requires a database connection configured via `LAW_DBSTR` or the individual `LAW_DB_*` variables (see the repository [README](../README.md#configuration)). Every page only reads, so the read-only connection works for a local check: `LAW_DBSTR="$LAW_CLAUDE" go run ./chambers/`.

Deployment: `Dockerfile` builds the binary into a distroless image; `.github/workflows/cicd--chambers.yml` builds and deploys it on a push to `main` that touches `chambers/`, `go/` or the module files.

## Pages

| Route | Page |
|---|---|
| `/` | The six sections, with a link from the treatises to the matrix of Stephen on Pleading (`/works/1107/cases`, the work's id written into `home.html`). Reads nothing from the database. |
| `/editions` | Every edition in the treatise view with what each method found in it (issue #470): the pipeline's citations, linked share and cases, from `edition_citation_counts`, and the same for Claude's page-by-page reading (issue #439), with the pages read, aggregated live from `moml_citations.llm_pages` and `llm_links`. A chip says whether each method has citations, and a line above the table counts the editions with pipeline citations, with LLM citations, with both and with neither. `q` searches title and author; `jur` is `us` or `uk`; `show` is `llm`, `pipeline` or `neither`; `sort` is `llm` (editions with an LLM reading first, the default), `cites`, `year` or `title`. An edition is its official copy: the other copies Claude read are not listed. |
| `/works` | Works with an edition in the treatise view: title, author, editions, years, US/UK, citations, linked share, cases. `q` searches title and author; `jur` is `us`, `uk` or `both`; `sort` is `cites`, `cases`, `editions`, `earliest` or `title`. |
| `/works/{id}` | A work, flagged when it is a gloss (`moml.works.gloss`): its editions (those outside the treatise view muted, derivatives flagged), a chart of citations per edition, and the cases cited most across its editions, with how many editions cite each and a link to the matrix of every case. |
| `/works/{id}/cases` | The cases a work cites, edition by edition (issue #437), built to read Stephen on Pleading (`/works/1107/cases`, issue #353): a matrix with the work's treatise editions as its columns, earliest first and coloured US or UK, and the cases their linked citations reach as its rows. A filled cell is an edition that cites the case, with the number of citations when more than one, linked to them; a shaded cell an edition that does not; a blank one an edition published before the case was decided. Above the cases, each edition's cases, the cases it is the first to cite, and the share of its citations that linked, since an empty cell may be a citation the linker did not resolve. `jur` narrows the columns to the `us` or the `uk` editions, and every count, and the first and last edition to cite a case, is then among those. A row also gives the number of editions that cite the case and the span of years between the first and the last of them. `sort` is `editions` (the cases cited by the most editions first, the default), `span` (the longest span first), `entered` (grouped by the first edition to cite the case), `left` (by the last) or `year` (the year decided). A page holds at most 5,000 cases, and fewer for a work with more than fifty editions, so that the table has at most 250,000 cells: limits set so that the heaviest works load in a browser in well under fifteen seconds. Stephen's cases are one page; Blackstone's 21,083 are 2,100 to a page. A column comes from one of two methods (issue #472): an edition Claude has read page by page (`moml_citations.llm_pages`, `llm_links`, issue #439) is shown from that reading, marked `LLM` under its year, and any other edition from the pipeline's `edition_case_citations`. An LLM column's linked share is the reading's own, and its filled cells link to the first page that cites the case, since the citations list holds only the pipeline's. Every edition of Stephen has a reading, which reaches 4,130 cases where the pipeline reached 3,282. Before the LLM tables exist the matrix is the pipeline's alone. |
| `/editions/{bibliographicid}` | An edition: the catalogue record, its subjects and LoC headings, links to Gale, its citation totals, the reporters it cites and their US/UK share, the cases it cites most, and every page on which a citation was found, volume by volume, with the page's type and section. |
| `/editions/{bibliographicid}/cases` | Every case the edition cites, paginated; `sort` is `cites`, `year` or `name`. |
| `/pages/{psmid}/{pageid}` | A page: the text as the detector read it, with every citation it found marked and the case name read before each marked beside it, and the citations in the order they appear with their names and links; `?text=original` shows the scan's OCR text unmarked. Previous and next page, and previous and next page with citations. |
| `/cases` | Cases ranked by the treatise editions that cite them, with works and citations alongside; `source` filters (`cap`, `er`, `code`, `stub`); `sort` is `editions`, `works` or `cites`. `q` is looked up as an exact cite in every source, then searched as a name. |
| `/cases/{source}/{id}` | A case: its record, how many editions and works cite it, citing editions by decade, the spellings it was cited under with their tiers and the share found on index and other non-body pages, the case names its citations were printed under and how many of them name this case, and the citing editions, paginated; then the CAP cases whose opinions cite it and, for a CAP case, the cases its own opinions cite (the 100 with the most citations, self-cites left out). |
| `/reporters` | The reporters with their spellings, citations, linked share and no-match count; `jur`, `type`, `q`, `sort`. |
| `/reporters/{standard}` | A reporter: its record, its spellings with how often each was found, its alternate abbreviations and CAP renumbering, its citations by status and tier (each linking to the citations), the cases reached through it, the editions citing it most, and its unmatched cites that recur. |
| `/citations` | The citation list. See the parameters below. |
| `/citations/{uuid}` | One citation: what was detected, the case name read before it and whether it names the linked case, what the linker did, the case, and the page it was found on with the citation and the name marked. |
| `/linking` | The linking dashboard: what was skipped, what linked and to which source, by reporter, the match tiers, and how far the detected case names reach by status, tier and source. |
| `/linking/tiers` | The match tiers charted over the corpus and by reporter. |
| `/linking/whitelist` | The whitelist extender: the spellings the detector found most often that the whitelist lacks, with candidate standards, producing CSVs for the seed migrations. It writes nothing. `corpus=cap` takes the spellings from the CAP opinions, with the citing cases of each. |
| `/linking/cap` | The CAP dashboard: the same sections over the citations in the CAP opinions, then the comparison with CAP's citation graph, in edges (a citing case and a cited CAP case): the totals, recall and precision by the citing case's year, the cited reporters where the graphs disagree most, the citing jurisdictions, how the disagreement spreads over the citing cases and the cases where it is heaviest, and the CAP spellings the whitelist lacks. Reporter names do not link, since `/reporters/{standard}` shows the treatises' figures. |
| `/linking/cap/tiers` | The match tiers of the CAP citations. |
| `/linking/cap/cases/{id}` | One citing CAP case against CAP's graph, read live: its edges in both graphs, ours only and CAP's only, with the citations behind ours and the case names read before them; each edge only CAP has explained by the most direct evidence (a citation we detected and did not link to the case, a citation of ours in its pages under another spelling, its cite in the opinion text with nothing detected, or its cite nowhere in the opinions); our links outside CAP; and the rest of what we detected. Says when the case is outside the comparison's scope. `/linking/cap/cases?id=` redirects to it. |
| `/linking/cap/reporters/{id}` | A cited CAP reporter (`cap.reporters.id`): its agreement, the cited cases drawing the most edges on one side, and those edges, 100 a page. `side` is `theirs` (CAP's only, the default) or `ours`. |
| `/api/linking-dashboard`, `/api/tiers`, `/api/whitelist-extender` | The JSON behind the three linking pages, cached for an hour. `corpus=cap` for the CAP opinions; a view not yet populated is a 503 that says to run `make db-maintenance`. |
| `/viz/jurisdictions` | Draft public visualization (`VISUALIZATIONS.md`, issue #216), full screen: for one jurisdiction and a range of years, a bar for each other jurisdiction its cases cite, or that cites it, from our links between the CAP opinions and the cases of CAP and the English Reports (`opinion_citations.jurisdiction_citations`). The United Kingdom is a jurisdiction beside the states, territories and federal courts. The query string holds the view: `j` (a `cap.jurisdictions` slug), `dir` (`cites` or `cited`), `count` (`citations`, `cases`, or `share`: a bar's citations as a share of the other jurisdiction's own total in that direction, ranked only with at least 100), `from` and `to`. |
| `/api/viz/jurisdictions`, `/api/viz/jurisdictions/{slug}`, `/api/viz/jurisdictions/totals` | The JSON behind it: the jurisdictions with their totals and years; every edge of one jurisdiction by year, citing and cited; and every jurisdiction's citations by year in each direction, home citations left out, the denominators of the share. The chart module is `static/viz/jurisdictions.js`; the shared look and feel is `static/viz/style.js`, and the regions that colour the bars, drawn from the Census Bureau's, are `static/viz/census.js`. |
| `/viz/field-code` | Draft public visualization (issue #117), full screen: figure 5 of Funk and Mullen, "The Spine of American Law" (AHR 2018) as an interactive D3 network, the 186 codes of civil procedure connected by the sections they borrowed from one another, each coloured by its distance from a draft of New York's Field Code, standing where the published figure placed them, with the small adjustments of `scripts/field-code-network/adjustments.json` (a stretch, and moves of single codes and labels to clear overlaps). A node can be dragged, the view panned by dragging and zoomed with buttons (never the wheel, which scrolls the page), and the codes colored instead by the region of their jurisdiction (`census.js`, with New York set apart in red); a code's tooltip lists the codes it borrowed from and the codes that borrowed from it, every borrowing of ten sections or more, drawn in the figure or not. The English statute the corpus calls GB1852 is labelled UK1852. The query string holds the view: `code`, the code whose line of descent is traced, and `color=region`. |
| `/api/viz/field-code/codes`, `/api/viz/field-code/borrowings` | The JSON behind it, served from files embedded in `data/` rather than the database: `scripts/field-code-network` derives them from the article's research compendium and the hand-edited SVG of its figure, which gives the positions, adjusted by its `adjustments.json` (see its doc comment); `figure_x`, `figure_y` are the figure's own positions and `layout_x`, `layout_y` the adjusted ones the chart draws; the borrowings are every pair touching a code of the figure, `in_figure` marking the 239 the figure draws. The files carry an ETag and `Cache-Control: no-cache`, and the page fetches them with `?v=` set to `assetVersion`, a hash of every embedded static and data file (`assets.go`), so a reload after a deploy sees new data; the static files are served with the same validators. The chart module is `static/viz/field-code.js`. |

The routes of the app before the redesign (`/treatises`, `/treatise`, `/case`, `/cite`, `/reporters/check`, `/unmatched`, `/normalized`, `/linking-dashboard`, `/tiers`, `/whitelist-extender`) redirect permanently to their new homes; `redirects.go` has the table.

### The citation list

`/citations` runs one of four query shapes, each served by an index, and shows the first 500 rows:

- `cite=<normalized cite>` finds the citations whose normalized form (the whitelist's standard spelling of the reporter, with the volume and page, after any renumbering into CAP: `2 Mass. 420`) is that string. `reporter=`, `volume=`, `page=` and optionally `year=` (for a reporter cited by year) are turned into the same lookup, including the renumbered form of a reporter in `reporters_diffvols`.
- `reporter=<standard>` alone returns a sample of the reporter's citations, in no particular order, through every spelling the whitelist maps to it.
- `edition=<bibliographicid>` returns the citations in an edition, in page order; add `case=<source:id>` for the citations from that edition to that case.
- `case=<source:id>` returns the citations linked to a case.

`status=` and `tier=` narrow any shape (`status=unprocessed` is a citation with no link row), and so do `name=` (the detected case name contains the string) and `names=` (`named`, `unnamed`, `agree` or `disagree`: whether the citation has a name and whether it names the linked case). `id=<uuid>` redirects to the citation's page.

### The case names

The detector records the case name printed before each citation (`citations_unlinked.case_name`, issue #387) and how it found it (`case_name_source`: `direct`, `parallel` for a name inherited from the preceding parallel cite, `table` for a plaintiff taken from the row above in a table of cases). The pages show the name beside the citation and, when the citation linked, say whether the name **agrees** with the case: a significant token of the name (three or more letters, not a stop word such as State, Co., Railroad) occurs as a word in the case's full name (`cap.cases.name`, both names of an English Reports case, the code reporter's name, or a stub's curated party names). The rule is one SQL fragment, `caseNameAgreementSQL` in `casename.go`, so the citation list can filter on it and every page gives the same verdict; it is loose on purpose, because the treatises' OCR misspells most names a little, and still agrees with a case picked at random only 0.7% of the time (issue #391). A name coloured green names the linked case; one in red does not.

## Data freshness

Two kinds of query serve the pages. Live queries read a page, a citation, a volume's pages or a case's citations, each bounded by an index: the unique index on `citations_unlinked (moml_treatise, moml_page, …)` for a volume or page, the partial indexes on the case-id columns of `citation_links` for a case, `cite_normalized` for a cite string, `reporter_abbr` for a reporter's spellings. Everything aggregated comes from materialized views, refreshed by `make db-maintenance` and so as of the last refresh, not the last linker run:

| View | Grain | Used by |
|---|---|---|
| `moml_citations.edition_citation_counts` | one treatise edition: the treatise view materialized, with its work, counts and cases | every list and per-case join, `/editions` |
| `moml_citations.work_citation_counts` | one work with a treatise edition | `/works`, `/works/{id}` |
| `moml_citations.edition_case_citations` | one edition and one case it cites (issue #213) | top cases, citing editions, the matrix of a work's cases |
| `moml_citations.case_edition_counts` | one case, with its name, year and cite copied in, ranked by citing editions | `/cases`, case summaries |
| `moml_citations.reporter_case_citations` | one reporter and one case reached through it | reporter pages |
| `moml_citations.edition_reporter_citations` | one edition and one reporter it cites | edition and reporter pages |
| `moml_citations.treatise_citation_counts` | one volume's citation totals | (through `edition_citation_counts`) |
| `moml_citations.citations_unmatched_top` | one unmatched cite string that recurs five times or more | reporter pages |
| `moml_citations.linking_dashboard_summary`, `_reporters`, `_tiers` | the corpus, a reporter, a reporter's status and tier | linking pages, reporter pages |
| `legalhist.top_reporters` | one detected spelling and its count | reporter spellings, whitelist extender |
| `opinion_citations.linking_dashboard_summary`, `_reporters`, `_tiers`, `top_reporters` | the same, for the CAP opinions | `/linking/cap`, `/linking/cap/tiers`, the extender with `corpus=cap` |
| `moml_citations.case_name_summary`, `opinion_citations.case_name_summary` | the citations of one status, tier and `case_name_source` (NULL for no name) | the dashboards' Case names section |
| `opinion_citations.case_case_citations` | one citing CAP case and one case its opinions' citations reach, with `self_cite` | case pages (both directions), the CAP case comparison |
| `opinion_citations.cap_graph_scope` | one citing case the comparison with CAP's graph covers | the case page's scope note |
| `opinion_citations.cap_graph_edges` | one edge, a citing case and a cited CAP case, in our links, CAP's graph or both | the reporter page |
| `opinion_citations.cap_graph_agreement` | the agreement by citing year and jurisdiction and cited jurisdiction and reporter (about 213K rows) | `/linking/cap`, the reporter page |
| `opinion_citations.cap_graph_case_agreement` | the agreement of one citing case | `/linking/cap` |
| `opinion_citations.jurisdiction_citations` | our CAP links by the citing case's jurisdiction and year and the cited case's jurisdiction (a cited English Reports case is `uk`; a citation is one opinion citing one case, a parallel citation counted once; about 109K rows) | `/viz/jurisdictions` |

The Field Code network (`/viz/field-code`) reads no view: its two arrays are JSON files embedded from `data/` (`data.go`), derived from the article's compendium by `scripts/field-code-network`, and served at `/api/viz/field-code/...` as a query's rows would be, so that moving them into the database later changes only the handlers.

A section that reads a view which does not exist yet or has not been populated (the states between deploying, applying a migration and running `make db-maintenance`) renders empty with a notice naming the view, instead of failing the page; `isUnavailable` in `server.go` recognizes the two SQLSTATEs.

`moml.treatises` itself is a view over regexes and subject joins that costs about a second to scan, which is why the lists read the materialized copy; looking one edition up in it by id is fast, and the edition, page and citation pages do that to say whether the edition is in the view.

## Things to keep in mind when reading the pages

- **Page text.** The page view shows the text the detector read: the scan's OCR text with the corrections of `legalhist.ocr_corrections` applied and the Law Reports series prefix moved behind the volume ("L. R. 5 Ch. 100" to "5 L. R. Ch. 100"), in that order, as `cite-detector-moml` does. A citation's raw string was cut from that text, so it can be marked. The corrections are loaded once per process; a change to the table needs a restart. A raw string that no longer occurs verbatim is looked for with its whitespace relaxed, and one still not found is listed after the located ones, unmarked.
- **Page identity.** `pageid` values repeat across volumes; every join of `moml.page`, `moml.page_ocrtext` and `moml.page_content` is on `psmid` and `pageid` together.
- **Rankings are led by noise.** Tables of cases in the treatises' indexes read "Taylor, 1", "Taylor, 2", and the detector for a single-volume reporter such as Taylor's North Carolina Reports fires on them, so a page-one case like *Bradberry v. Hooks* tops the ranking with thousands of citing editions. The case page makes this visible: the spellings it was cited under, the tiers they linked through, and the share of the citations found on index and other non-body pages. The works count is there to look past it; the fix belongs to the detector.
- **Pin cites.** A citation to an interior page of a case is a `no_match` (`us_page_absent` / `uk_page_absent`), not a link: the page-range matching that once resolved pin cites was removed in issue #393, because most of the links it made were to the wrong case.
- **Statutes and junk.** Statute series and junk spellings are turned away before the linker probes anything, so they carry no tier and are not counted among a reporter's citations.

## Architecture

Single-binary Go web server using `net/http` (Go 1.22 route patterns, no router), `html/template`, and `embed.FS` for the templates and static files.

| File | Purpose |
|---|---|
| `main.go` | Flags, logger, connection pool, server with timeouts, signal shutdown |
| `server.go` | The `server` type every handler hangs off: rendering, error pages, timeouts, the unavailable-view check, the OCR replacer, and `collect`, the generic row scanner |
| `routes.go` | Every route, the static files, the legacy redirects, and the home page |
| `works.go`, `editions.go`, `pages.go`, `cases.go`, `reporters.go`, `citations.go` | One entity each: its types, its queries and its handlers |
| `linking.go`, `whitelist.go` | The Detecting & linking section and its JSON APIs, for both corpora: `linkingCorpus` names each one's schema and URLs |
| `capgraph.go` | The CAP links against CAP's citation graph: the dashboard's comparison section, the case and reporter pages, and the rules that explain an edge only CAP has |
| `casemeta.go` | `CaseRef` and the SQL fragments that join the four case sources the same way everywhere |
| `casename.go` | `DetectedName`, the case name read before a citation: its sources, the SQL agreement rule, and locating the name in the page text |
| `vocabulary.go` | The statuses and tiers: labels, glosses, colours and order, keyed by the constants in `go/citations`, and handed to the linking pages' scripts |
| `links.go` | Every URL Chambers builds for itself, and the Gale links |
| `format.go`, `pagination.go`, `templates.go`, `redirects.go`, `logger.go` | Template functions, paging, template parsing, the redirect table, the JSON logger |

Templates live in `templates/`. `baseof.html` is the layout (navbar, breadcrumbs, notices, shared CSS); the files whose names begin with an underscore are partials (`pagination`, `chip`, `case`, `top_cases`, `notice`, `linking_nav`, and `cap_graph`, the CAP dashboard's comparison section); every other file is a page and is parsed with the layout and the partials, discovered rather than listed. Charts use Observable Plot from esm.sh; the work and case pages, and the comparison with CAP's graph, embed their data in the page; the linking pages fetch theirs from the APIs.

## Tests

`go test ./chambers/` needs no database. The tests parse every template and render the database-free pages (the linking dashboard for each corpus and the two CAP comparison pages included), check that every `Tier*` and `Status*` constant in `go/citations` has a vocabulary entry, check the corpora's schema names and URLs and the rules that explain an edge only CAP's graph has, exercise the citation locating and highlighting, the LoC heading grouping, the URL builders, the citation-filter shapes, pagination and formatting, and request the home page, the static files and every legacy redirect through `httptest`.

To check a page against the database, run the app with the read-only connection on a spare port and `curl` it; the queries that matter for speed are bounded as described above, and the largest edition (seven volumes, 285K citations) renders in about three seconds.

## Adding a page

1. Put its types, queries and handler in the entity's file (or a new one). Query through `collect`; read aggregates from a view and wrap the call in `optional` so an unpopulated view becomes a notice.
2. Add the template to `templates/`; it is parsed automatically. Give the handler's data a `Page` (title, section, crumbs).
3. Register the route in `routes.go`, and build its URL in `links.go` if other pages link to it.
4. Add a test if there is logic that does not need the database.
