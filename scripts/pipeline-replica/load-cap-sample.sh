#!/usr/bin/env bash
# Load a sample of CAP's citing cases into the replica, so that the CAP
# detector and linker can be measured on it (issue #522).
#
#   scripts/pipeline-replica/load-cap-sample.sh
#
# The replica (create.sh) holds the lookup tables and all of cap.cases and
# cap.citations, but none of the opinions. This copies, for a sample of the
# cases the comparison with CAP's graph covers (opinion_citations.cap_graph_scope:
# decided by 1920, with an opinion, in CAP's graph):
#
#   cap.opinions                the opinions' text, for the detector
#   eval.cap_sample             the cases, and which are the random ones
#   eval.cap_base_cu, _cl       production's detections and links for them
#   eval.cap_graph              CAP's own edges from them (the 2020 graph)
#
# The sample is every case whose id is 3 mod 67 (1.5%, "random"), and, because
# issue #522 is about them, more of Missouri and Pennsylvania (1 mod 8) and of
# New York (1 mod 40): about 31,000 cases and 300 MB of text. The ids decide
# it, so the sample is the same every time.
#
# The real database is read through LAW_CLAUDE, the read-only user, with
# SELECT alone. Everything written goes to the replica.
set -euo pipefail

REPLICA_URL="${REPLICA_URL:-postgres://postgres:law@127.0.0.1:${REPLICA_PORT:-55432}/law?sslmode=disable}"
case "$REPLICA_URL" in
  *@127.0.0.1:*|*@localhost:*) ;;
  *) echo "REPLICA_URL must be a local database; refusing $REPLICA_URL" >&2; exit 2 ;;
esac
: "${LAW_CLAUDE:?set LAW_CLAUDE to the read-only connection string}"

SAMPLE="SELECT id FROM opinion_citations.cap_graph_scope
        WHERE id % 67 = 3
           OR (jurisdiction IN (37, 6) AND id % 8 = 1)
           OR (jurisdiction = 1 AND id % 40 = 1)"

src() { psql "$LAW_CLAUDE" -X -q -v ON_ERROR_STOP=1 -c "\\copy ($1) to stdout"; }
dst() { psql "$REPLICA_URL" -X -q -v ON_ERROR_STOP=1 -c "\\copy $1 from stdin"; }

psql "$REPLICA_URL" -X -q -v ON_ERROR_STOP=1 <<'SQL'
create schema if not exists eval;
truncate opinion_citations.citations_unlinked cascade;
truncate cap.opinions cascade;
drop table if exists eval.cap_sample, eval.cap_base_cu, eval.cap_base_cl, eval.cap_graph;
create table eval.cap_sample (id bigint primary key, random boolean not null, jurisdiction bigint, decision_year integer);
create table eval.cap_base_cu (like opinion_citations.citations_unlinked);
create table eval.cap_base_cl (like opinion_citations.citation_links);
create table eval.cap_graph (cites_from bigint not null, cites_to bigint not null);
SQL

echo "cases" >&2
src "SELECT id, id % 67 = 3, jurisdiction, decision_year FROM opinion_citations.cap_graph_scope WHERE id IN ($SAMPLE)" | dst "eval.cap_sample"
echo "opinions" >&2
src "SELECT \"case\", type, author, text, id FROM cap.opinions WHERE \"case\" IN ($SAMPLE)" | dst "cap.opinions (\"case\", type, author, text, id)"
echo "production's detections and links" >&2
# The replica may be ahead of production by a branch's migrations, so each
# table is copied by the columns production has.
cols() { psql "$LAW_CLAUDE" -X -q -At -c "SELECT string_agg(quote_ident(column_name), ', ' ORDER BY ordinal_position) FROM information_schema.columns WHERE table_schema = 'opinion_citations' AND table_name = '$1'"; }
CU="$(cols citations_unlinked)"
CL="$(cols citation_links)"
src "SELECT $CU FROM opinion_citations.citations_unlinked WHERE cap_case IN ($SAMPLE)" | dst "eval.cap_base_cu ($CU)"
src "SELECT cl.${CL//, /, cl.} FROM opinion_citations.citation_links cl JOIN opinion_citations.citations_unlinked cu ON cu.id = cl.citation_id WHERE cu.cap_case IN ($SAMPLE)" | dst "eval.cap_base_cl ($CL)"
echo "CAP's graph" >&2
src "SELECT cites_from, cites_to FROM cap_citations.citations WHERE cites_from IN ($SAMPLE)" | dst "eval.cap_graph"

psql "$REPLICA_URL" -X -q -v ON_ERROR_STOP=1 <<'SQL'
create index on eval.cap_base_cu (id);
create index on eval.cap_base_cl (citation_id);
create index on eval.cap_graph (cites_from, cites_to);
analyze cap.opinions; analyze eval.cap_sample; analyze eval.cap_base_cu; analyze eval.cap_base_cl; analyze eval.cap_graph;
select (select count(*) from eval.cap_sample) as cases,
       (select count(*) from eval.cap_sample where random) as random_cases,
       (select count(*) from cap.opinions) as opinions,
       (select count(*) from eval.cap_base_cu) as production_detections,
       (select count(*) from eval.cap_graph) as cap_graph_edges;
SQL
