#!/usr/bin/env bash
# Build a local replica of what the citation pipeline reads, for measuring a
# change to the detector or the linker and for trying a migration before it is
# applied to the real database (issue #496).
#
#   scripts/pipeline-replica/create.sh [--sampler DIR]
#
# It starts a throwaway Postgres 17 in Docker, loads db/schema.sql into it, and
# copies in:
#
#   - the lookup tables the detectors and linkers load (the whitelist and the
#     reporter tables, the cite strings of CAP, the FreeLaw crosswalk and the
#     English Reports, the stubs), whole;
#   - the pages Claude read: every page of the volumes in
#     moml_citations.llm_pages (Stephen on Pleading, issue #439) and, with
#     --sampler, the pages of a local run of llm-sampler (issue #442), with
#     the readings themselves;
#   - the pipeline's current rows for those pages, as eval.base_cu and
#     eval.base_cl, to compare a run with.
#
# The real database is only ever read, through LAW_CLAUDE. Nothing here uses
# LAW_DBSTR. The replica is about 6 GB and takes ten minutes to build; to
# rebuild it, remove the container (docker rm -f -v lawpg) and run this again.
set -euo pipefail

PORT="${REPLICA_PORT:-55432}"
REPLICA_URL="${REPLICA_URL:-postgres://postgres:law@127.0.0.1:$PORT/law?sslmode=disable}"
CONTAINER="${REPLICA_CONTAINER:-lawpg}"
SAMPLER=""
while [ $# -gt 0 ]; do
  case "$1" in
    --sampler) SAMPLER="$2"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

: "${LAW_CLAUDE:?set LAW_CLAUDE, the read-only connection to the real database}"
case "$REPLICA_URL" in
  *@127.0.0.1:*|*@localhost:*) ;;
  *) echo "REPLICA_URL must be a local database; refusing $REPLICA_URL" >&2; exit 2 ;;
esac
[ -f db/schema.sql ] || { echo "run this from the root of the repository" >&2; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"

real()    { psql "$LAW_CLAUDE" -q -X -v ON_ERROR_STOP=1 "$@"; }
replica() { PGOPTIONS="-c client_min_messages=warning" psql "$REPLICA_URL" -q -X -v ON_ERROR_STOP=1 "$@"; }

# copy TABLE [SELECT]: one table from the real database into the replica. The
# replica is loaded with its foreign keys off, since only part of each corpus
# is copied.
copy() {
  local table="$1" query="${2:-select * from $1}"
  real -c "\\copy ($query) to stdout" |
    replica -c "set session_replication_role = replica" -c "\\copy $table from stdin"
  # The count is of the table alone: $table may carry a column list.
  echo "  ${table%% (*}: $(replica -Atc "select count(*) from ${table%% (*}")"
}

echo "== starting $CONTAINER"
if ! docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  # No WAL to speak of and no fsync: the replica can always be rebuilt.
  docker run -d --name "$CONTAINER" -e POSTGRES_PASSWORD=law -p "127.0.0.1:$PORT:5432" --shm-size=1g postgres:17 \
    -c shared_buffers=1GB -c wal_level=minimal -c max_wal_senders=0 -c max_wal_size=512MB \
    -c fsync=off -c synchronous_commit=off -c full_page_writes=off \
    -c maintenance_work_mem=512MB -c work_mem=128MB >/dev/null
  until docker exec "$CONTAINER" pg_isready -q -U postgres; do sleep 1; done
  sleep 2
fi
ADMIN_URL="${REPLICA_URL%/law?*}/postgres?${REPLICA_URL#*\?}"
for role in law_admin law_dev law_service law_claude; do
  psql "$ADMIN_URL" -q -X -c "create role $role" 2>/dev/null || true
done
psql "$ADMIN_URL" -q -X -c "alter role law_admin superuser"
if psql "$ADMIN_URL" -Atc "select 1 from pg_database where datname = 'law'" | grep -q 1; then
  echo "the replica database already exists; remove the container to rebuild it" >&2
  exit 1
fi
psql "$ADMIN_URL" -q -X -c "create database law"

echo "== loading db/schema.sql"
psql "$REPLICA_URL" -q -X -f db/schema.sql >/dev/null

echo "== the lookup tables"
for t in legalhist.reporters legalhist.whitelist legalhist.reporters_abbreviations legalhist.reporters_diffvols \
         legalhist.ocr_corrections legalhist.code_reporter english_reports.cases \
         cap.jurisdictions cap.courts cap.reporters cap.volumes legalhist.cap_jurisdiction_codes \
         moml.works moml.editions moml.volumes moml.edition_subjects moml.edition_loc_subjects \
         moml.hathitrust_volumes moml.duplicate_copies moml.volume_sets; do
  copy "$t"
done
# The stub registry holds a row for every string the linkers made a stub
# for, most of them cited too seldom to be stubs (issue #533). The replica
# takes the ones that are: those a link of the real database points at, and
# the identified ones. run.sh relies on that to tell which stub links stand.
copy legalhist.stub_cases "select s.* from legalhist.stub_cases s where exists (select 1 from moml_citations.citation_links cl where cl.stub_cite = s.cite) or exists (select 1 from opinion_citations.citation_links cl where cl.stub_cite = s.cite) or exists (select 1 from legalhist.stub_case_metadata m where m.cite = s.cite) or exists (select 1 from moml_citations.llm_links l where l.stub_cite = s.cite)"
# REPLICA_SKIP_LARGE=1 leaves the three large tables empty, which is enough to
# try a migration and far quicker, but not to run the linker.
LIMIT=""
[ -n "${REPLICA_SKIP_LARGE:-}" ] && LIMIT=" limit 0"
copy 'cap.citations (cite, type, "case")' "select cite, type, \"case\" from cap.citations$LIMIT"
# cap.cases is 7 GB, nearly all of it columns the pipeline never reads. Only
# the ones it reads are copied, and the rest filled with empty values.
copy "cap.cases (id, name_abbreviation, name, decision_year, decision_date, first_page, last_page, volume, reporter, court, jurisdiction, url, frontend_url, frontend_pdf_url, decision_date_raw, first_page_raw, last_page_raw, analysis, provenance, judges, parties, attorneys, last_updated, imported)" \
     "select id, name_abbreviation, left(name, 150), decision_year, decision_date, first_page, last_page, volume, reporter, court, jurisdiction, '', '', '', '', '', '', '{}', '{}', '[]', '[]', '[]', now(), now() from cap.cases$LIMIT"
# freelaw.cite_to_cap is a materialized view over tables too large to copy;
# the replica holds its rows as a table of the same name.
replica -c "drop materialized view if exists freelaw.cite_to_cap cascade" \
        -c "create table freelaw.cite_to_cap (cite text, cap_case_id bigint not null)"
copy freelaw.cite_to_cap "select cite, cap_case_id from freelaw.cite_to_cap$LIMIT"

echo "== the pages Claude read"
copy moml_citations.llm_pages
copy moml_citations.llm_links
replica -c "create schema if not exists eval"
# The pages are asked for by key, in lists, so that the real database answers
# from its indexes: a subquery or an OR here makes it read all 54 million
# citations.
STEPHEN="$(replica -Atc "select string_agg(distinct quote_literal(psmid), ',') from moml_citations.llm_pages")"
PAGES="select * from moml.page where psmid in ($STEPHEN)"
TEXTS="select * from moml.page_ocrtext where psmid in ($STEPHEN)"
CITES="select * from moml_citations.citations_unlinked where moml_treatise in ($STEPHEN)"
if [ -n "$SAMPLER" ]; then
  python3 "$HERE/load-sample.py" "$SAMPLER" "$REPLICA_URL"
  values="$(replica -Atc "select string_agg(format('(%L,%L)', psmid, pageid), ',') from eval.s_pages")"
  PAGES="$PAGES union select * from moml.page where (psmid, pageid) in ($values)"
  TEXTS="$TEXTS union select * from moml.page_ocrtext where (psmid, pageid) in ($values)"
  CITES="$CITES union select * from moml_citations.citations_unlinked where (moml_treatise, moml_page) in ($values)"
fi
copy moml.page "$PAGES"
copy moml.page_ocrtext "$TEXTS"
replica -c "create table eval.base_cu (like moml_citations.citations_unlinked)" \
        -c "create table eval.base_cl (like moml_citations.citation_links)"
copy eval.base_cu "$CITES"
copy eval.base_cl "select cl.* from moml_citations.citation_links cl where cl.citation_id in (select id from ($CITES) c)"

replica -c "analyze"
echo "== done. Score the real database's rows for these pages with:"
echo "   psql \"$REPLICA_URL\" -v cu=eval.base_cu -v cl=eval.base_cl -f scripts/pipeline-replica/score.sql"
