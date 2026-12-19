#!/usr/bin/env bash
# Run this checkout's detector and linker over the replica's pages and score
# the result against Claude's readings (issue #496).
#
#   scripts/pipeline-replica/run.sh [--link-only]
#
# The programs are built from the working tree, so run it from the worktree of
# the branch to be measured. --link-only keeps the detections already in the
# replica and reruns the linker alone, for a change that touches only the
# linker or the lookup tables. Apply a branch's migrations to the replica
# first:
#
#   dbmate --url "$REPLICA_URL" --migrations-dir db/migrations \
#          --migrations-table sys_admin.migrations_dbmate --no-dump-schema up
#
# The programs take their database from LAW_DBSTR, which is set here to the
# replica for them alone; the real database is never touched.
set -euo pipefail

REPLICA_URL="${REPLICA_URL:-postgres://postgres:law@127.0.0.1:${REPLICA_PORT:-55432}/law?sslmode=disable}"
case "$REPLICA_URL" in
  *@127.0.0.1:*|*@localhost:*) ;;
  *) echo "REPLICA_URL must be a local database; refusing $REPLICA_URL" >&2; exit 2 ;;
esac
[ -f go.mod ] || { echo "run this from the root of the repository or of a worktree" >&2; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
BIN="$(mktemp -d)"
trap 'rm -rf "$BIN"' EXIT

go build -o "$BIN/" ./cite-detector-moml/ ./cite-linker/
export LAW_DBSTR="$REPLICA_URL"
STARTED="$(psql "$REPLICA_URL" -X -Atc "select now()")"
if [ "${1:-}" != "--link-only" ]; then
  psql "$REPLICA_URL" -q -X -c "truncate moml_citations.citations_unlinked cascade" 2>/dev/null
  "$BIN/cite-detector-moml" --workers 8 2> "$BIN/detect.log" || { tail -5 "$BIN/detect.log" >&2; exit 1; }
else
  psql "$REPLICA_URL" -q -X -c "truncate moml_citations.citation_links"
fi
psql "$REPLICA_URL" -q -X -c "analyze moml_citations.citations_unlinked"
"$BIN/cite-linker" --batch-size=4000 --workers=8 2> "$BIN/link.log" || { tail -5 "$BIN/link.log" >&2; exit 1; }
# The linker links every citation of a reporter no source holds to a stub it
# makes, and on the real database make db-stubs then keeps the links to the
# stubs cited five times or more (issue #533). A few thousand pages cannot
# count that, so here a stub link stands when its stub was in the registry as
# the replica was loaded, which holds the stubs the real ledgers link to. The
# links to the stubs this run made are set back to no_match, as make db-stubs
# would set them, and those stubs are deleted, to leave the registry as loaded.
psql "$REPLICA_URL" -q -X -v ON_ERROR_STOP=1 -v started="$STARTED" <<'SQL'
update moml_citations.citation_links cl
set status = 'no_match',
    match_tier = case when (select r.jurisdiction like 'uk%' from legalhist.reporters r
                            where r.reporter_standard = cl.reporter_standard)
                      then 'uk_reporter_absent' else 'us_reporter_absent' end,
    stub_cite = null,
    cite_linked = null
from legalhist.stub_cases s
where s.cite = cl.stub_candidate and cl.status = 'linked_stub' and s.created_at >= :'started';
delete from legalhist.stub_cases where created_at >= :'started';
SQL
psql "$REPLICA_URL" -X -v cu=moml_citations.citations_unlinked -v cl=moml_citations.citation_links -f "$HERE/score.sql"
