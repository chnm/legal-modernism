# A replica for measuring the pipeline

These scripts build a local copy of what the citation pipeline reads, run the
detector and the linker of a checkout over the pages Claude has read, and
score the result against Claude's readings (issue #496). They are how the
changes under issue #479 were measured.

Use them to:

- measure a change to the detector, the linker, the whitelist or the reporter
  tables before it is merged;
- try a migration, up and down, before it is applied to the real database;
- run the database integration tests, which need a throwaway database
  (`LAW_TEST_DBSTR`; create a second database in the same container for that,
  since those tests drop and rebuild schemas).

Nothing here writes to the real database. It is read through `LAW_CLAUDE`, and
the programs are pointed at the replica by setting `LAW_DBSTR` for them alone.

## Build it

```bash
scripts/pipeline-replica/create.sh --sampler tmp/llm-sampler
```

This needs Docker, `psql` and `LAW_CLAUDE`, about 6 GB of disk, and ten
minutes. It starts a Postgres 17 container named `lawpg` on port 55432, loads
`db/schema.sql`, and copies in the lookup tables, the pages of the volumes in
`moml_citations.llm_pages` (Stephen on Pleading, issue #439), and the
pipeline's current rows for those pages (`eval.base_cu`, `eval.base_cl`).

`--sampler DIR` adds the pages of a local run of `llm-sampler` (issue #442)
and its records, as `eval.s_pages` and `eval.s_cites`. Those records are not in
the real database or in Git, so without the directory only Stephen is scored.

Two things differ from the real database. `cap.cases` holds only the columns
the pipeline reads. `freelaw.cite_to_cap` is a table, not a materialized view.

`REPLICA_SKIP_LARGE=1` leaves `cap.cases`, `cap.citations` and
`freelaw.cite_to_cap` empty: enough to try a migration, not to link.

## Measure a change

From the worktree of the branch:

```bash
export REPLICA_URL='postgres://postgres:law@127.0.0.1:55432/law?sslmode=disable'

# the real database's rows, as they were when the replica was built
psql "$REPLICA_URL" -v cu=eval.base_cu -v cl=eval.base_cl -f scripts/pipeline-replica/score.sql

# the branch's migrations, if it has any
dbmate --url "$REPLICA_URL" --migrations-dir db/migrations \
       --migrations-table sys_admin.migrations_dbmate --no-dump-schema up

# this checkout's detector and linker, scored
scripts/pipeline-replica/run.sh              # or --link-only
```

A run takes about half a minute. Before any change, `run.sh` on `main` should
give the same numbers as the first command; if it does not, the replica is out
of date with the real database.

## The CAP opinions

`create.sh` loads none of `cap.opinions`. To measure the CAP detector and
linker, load a sample of the citing cases (issue #522):

```bash
scripts/pipeline-replica/load-cap-sample.sh
```

It copies, through `LAW_CLAUDE`, the opinions of about 31,000 cases decided by
1920: every case whose id is 3 mod 67, and more of Missouri, Pennsylvania and
New York. With them come the real database's detections and links for those
cases (`eval.cap_base_cu`, `eval.cap_base_cl`) and CAP's own citation graph
from them (`eval.cap_graph`), to compare a run with. `eval.cap_sample` says
which cases are the random ones. Then, from the worktree of the branch:

```bash
go build -o /tmp/bin/ ./cite-detector-cap/ ./cite-linker-cap/
psql "$REPLICA_URL" -c 'truncate opinion_citations.citations_unlinked cascade'
LAW_DBSTR="$REPLICA_URL" /tmp/bin/cite-detector-cap --max-year 1920 --workers 8
LAW_DBSTR="$REPLICA_URL" /tmp/bin/cite-linker-cap --batch-size=4000 --workers=8
```

For a change to the linker or the lookup tables alone, truncate
`opinion_citations.citation_links` and run the linker. There are no readings
by Claude of these opinions, so there is no score: compare the statuses with
production's, and a new kind of link with CAP's graph. A link CAP's graph
lacks is not thereby wrong. On this sample the graph has 85% of the links
made at `cap_direct` and 22% of the pin cites linked by a full name
(`cap_name_pin`), which CAP's graph mostly does not hold, so a new tier is
judged against the tier it resembles.

## Read the score

The unit is a (page, case) pair: a page, and a case linked from it. **Recall**
is the share of the pairs Claude linked that the pipeline also links.
**Precision** is the share of the pipeline's pairs that Claude also linked,
given for links to a source and for links to stubs, and by tier.

Claude's readings were made with the pipeline's own detections and links in
front of it, and they are not ground truth. A pair only one of the two has is
a disagreement to look at, not a proven error. The score is for comparing two
runs over the same pages.

On 2026-12-01 the real database scored 46.6% recall and 92.5% precision on
1,050 random pages, and 34.2% and 87.8% on Stephen on Pleading.

## The stub registry

The linker writes `legalhist.stub_cases` as it links (issue #533), so a run on
the replica adds the stubs of the replica's own citations to the copy of the
real registry it was loaded with, and it links every citation of a reporter
no source holds to a stub. On the real database `db/stub_cases.sql` then
keeps the links to the stubs cited five times or more. It can be run on the
replica, but there it counts a string's citations in a few thousand pages, so
it takes back nearly every stub link the real database keeps and prunes
nearly the whole registry. `run.sh` does not run it. It keeps a stub link
when the stub was in the registry as loaded, which `create.sh` fills with the
stubs the real ledgers link to, sets the others back to `no_match`, and
deletes the stubs the run made, so the score is of what the real database
would hold. To run `db/stub_cases.sql` itself on the replica, copy
`legalhist.stub_cases` aside first and put it back after, without
`TRUNCATE ... CASCADE`, which would empty `llm_links` too.

## Other queries kept here

`english-reports-slipped-titles.sql` chose the Murrell entries that issue
#460 moved between records of `english_reports.cases`. It writes its working
tables to `eval`, so it belongs on the replica; its header says how to rerun
it.
