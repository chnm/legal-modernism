#!/usr/bin/env bash
#
# Rebuild all citation data in one run, from a workstation with ssh access to
# hopper (issues #321 and #533): both corpora, the MOML treatises and the
# opinions of the Caselaw Access Project (issue #74), and every database step,
# pending migrations included. The phases, in order:
#
#   preflight           check tools, database, ssh, and the queue; ask once
#   migrate             make db-up, when migrations are pending
#   sync                make sync-hopper: build the linux binaries, rsync them
#                       and the slurm scripts to hopper, in every run that
#                       submits a job
#   truncate-citations  TRUNCATE each corpus's citations_unlinked CASCADE
#   detect-moml         sbatch cite-detector-moml on hopper and wait (~55m,
#                       about 50 of them scanning on 24 CPUs)
#   detect-cap          sbatch cite-detector-cap and wait (~10m)
#   truncate-links      TRUNCATE each corpus's citation_links
#   link-moml           sbatch cite-linker and wait (~10m for a full rebuild)
#   link-cap            sbatch cite-linker-cap and wait (~3m)
#   stubs               make db-stubs: keep the stub links to strings cited five
#                       times or more, take the rest back to no_match
#   maintenance         make db-maintenance: vacuum, refresh materialized views
#
# A full rebuild takes about an hour and a half, nearly all of it the MOML
# detector. --from PHASE starts later in the list, which is how the shorter
# runs are made: --from truncate-links relinks both corpora after a whitelist
# or linker change, and --from link-moml links whatever is new. --corpus moml
# or --corpus cap leaves the other corpus's tables and jobs alone.
#
# The jobs always run the programs of this checkout. sync runs in every run
# that submits a job, wherever --from starts it (issue #548): it costs seconds
# and sends nothing when nothing changed, and without it a relink after a
# linker change ran the binaries the last full run had left on hopper, every
# phase reporting ok. --skip-sync is for the run that means to use those.
#
# Each corpus is linked once. The linker makes the stub case for a citation
# whose reporter no source holds as it links (issue #533), so there is no
# registry to build between two linker passes. A stub is still a string cited
# five times or more: the stubs phase counts, once both corpora are linked,
# and sets the links to the rest back to no_match with an UPDATE, so nothing
# one corpus's run does needs a relink of the other. Until 2026-12 a rebuild
# was linker, make db-stubs, truncate, linker again, for one corpus per
# invocation, and a relink of the other corpus after it.
#
# The jobs run one at a time, never a CAP job beside a MOML one: the database
# allows 97 connections, a detector opens up to 64 and a linker 34.
#
# The database steps run here, through the Makefile targets, against
# LAW_DBSTR. The Slurm jobs run on hopper and are watched by polling
# squeue over short ssh connections, so a laptop that sleeps or loses its
# network picks up where it left off instead of losing the run. Hopper asks
# for a password and a Duo push, so the preflight signs in once by opening an
# ssh master connection, and every later connection, the rsync of make
# sync-hopper included, goes through it (issue #448). If the master dies, the
# script asks to sign in again, with a bell and a notification, before a phase
# that reaches hopper or while it waits on a job. The master stays up for an
# hour after the run, so a run chained after it signs in without asking. Pass or fail
# comes from the Slurm job state, not the program's exit code: the detector
# exits 1 on a wall-time SIGTERM as well as on a real failure. A job that hits
# its wall time is resubmitted once: the linker resumes from committed work,
# and a detector rescans from the first row but inserts nothing twice.
#
# Nothing asks for anything after the preflight: it signs in to hopper, lists
# the migrations it will apply and the tables it will truncate, and asks once.
#
# Failure is loud: a non-zero exit, a banner naming the phase and the command
# to resume, the tail of the fetched job log, a terminal bell, and a macOS
# notification. Ctrl-C never cancels a Slurm job; it prints the job id and the
# `--from PHASE --job ID` command that reattaches to it.
#
# Written in bash rather than Go at the maintainer's request: it is glue
# around make, psql, ssh, and sbatch, and there is nothing to test in Go.
# Compatible with the bash 3.2 that ships with macOS, like db/maintenance.sh:
# indexed arrays only, no mapfile, no associative arrays.
#
# Usage:
#   caffeinate -i ./scripts/pipeline.sh            # the full rebuild, both corpora
#   ./scripts/pipeline.sh --from truncate-links    # relink after a whitelist change
#   ./scripts/pipeline.sh --from link-moml         # routine incremental link
#   caffeinate -i ./scripts/pipeline.sh --corpus cap   # the CAP corpus alone
#   ./scripts/pipeline.sh --dry-run                # print every command, run none
#   ./scripts/pipeline.sh --help

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

# --- Configuration -----------------------------------------------------------

# The ssh alias for the cluster, the same one the Makefile's sync-hopper uses.
HOPPER=hopper

# Hopper asks for a password and a Duo push (issue #448), so the script signs
# in once, in the preflight, by opening an ssh master connection, and every
# later ssh goes through the master's socket. BatchMode stays on for those, so
# nothing but ensure_master ever prompts. %C is a hash of the host, port and
# user, short enough for macOS's 104-byte limit on a socket path. The master
# outlives the run by SSH_PERSIST of idleness, so a run chained after this one
# reuses it without another Duo push.
SSH_CONTROL="$HOME/.ssh/pipeline-%C"
SSH_PERSIST=1h
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=30 -o ServerAliveInterval=15 -o ServerAliveCountMax=2
          -o ControlMaster=no -o "ControlPath=$SSH_CONTROL")
# make sync-hopper's rsync goes through the master too.
export RSYNC_RSH="ssh ${SSH_OPTS[*]}"
MASTER_OPENED=0   # set by ensure_master when it had to open a new master

# The corpora, in the order their jobs run. --corpus all (the default) takes
# both; --corpus moml or cap takes one, and CORPORA holds the choice.
ALL_CORPORA=(moml cap)
CORPUS=all
CORPORA=()

# Slurm job names (the --job-name in each slurm script), for both corpora.
# Preflight checks the queue for all four whatever the corpus, because a CAP
# job and a MOML job must never run at the same time (the reason is there).
ALL_JOBS="cite-detector-moml,cite-linker,cite-detector-cap,cite-linker-cap"

# The last line each program logs (JSON to stderr) when it finishes properly.
# The CAP programs log the same lines as the MOML ones, so the markers are
# shared; only the numeric fields on the detector's line differ, and those
# are per corpus (corpus_setting detector-fields).
DETECTOR_DONE='"msg":"done detecting citations"'
LINKER_DONE='"msg":"done linking citations"'

LOCK_TIMEOUT=60s   # how long a TRUNCATE waits for a lock before failing

HEARTBEAT=600   # seconds between "still running" lines while waiting on a job
SACCT_RETRIES=6 # how many times, 10s apart, to ask sacct for a final state

# What differs between the corpora: the jobs to submit (make sync-hopper puts
# slurm/NAME.sh at ~/legal-modernism/jobs/NAME.sh on hopper, NAME being the
# job's name), the numeric fields to report from the detector's done line,
# the tables to truncate, and what the confirmation says each truncate costs
# to rebuild. A function and not a table, for bash 3.2.
corpus_setting() {  # corpus_setting moml|cap KEY
  case "$1:$2" in
    moml:detector-job)    echo cite-detector-moml ;;
    moml:linker-job)      echo cite-linker ;;
    moml:detector-fields) echo "pages_processed citations_saved" ;;
    moml:citations-table) echo moml_citations.citations_unlinked ;;
    moml:links-table)     echo moml_citations.citation_links ;;
    moml:citations-note)  echo "every citation detected in the treatises, about 56M rows and 50 minutes of scanning to rebuild; CASCADE also empties citation_links" ;;
    moml:links-note)      echo "every link from the treatises; the linker rebuilds them in about ten minutes" ;;
    cap:detector-job)     echo cite-detector-cap ;;
    cap:linker-job)       echo cite-linker-cap ;;
    cap:detector-fields)  echo "opinions_processed citations_saved" ;;
    cap:citations-table)  echo opinion_citations.citations_unlinked ;;
    cap:links-table)      echo opinion_citations.citation_links ;;
    cap:citations-note)   echo "every citation detected in the CAP opinions, about 9.8M rows and a few minutes of scanning to rebuild; CASCADE also empties citation_links" ;;
    cap:links-note)       echo "every link from the CAP opinions; the linker rebuilds them in minutes" ;;
    *) return 1 ;;
  esac
}

# Every phase, in order. A phase named for a corpus (detect-cap, link-moml)
# runs only when that corpus is chosen; the truncates act on the chosen
# corpora. preflight and migrate run in every run, whatever --from says, and
# so does sync when the run has a detector or a linker to submit.
PHASES=(preflight migrate sync truncate-citations detect-moml detect-cap truncate-links link-moml link-cap stubs maintenance)
ALWAYS_PHASES=(preflight migrate)

phase_corpus() {  # phase_corpus PHASE: the corpus a per-corpus phase belongs to, or nothing
  case "$1" in
    detect-moml|link-moml) echo moml ;;
    detect-cap|link-cap)   echo cap ;;
  esac
}

# --- Options and state -------------------------------------------------------

FROM=""
JOB_ATTACH=""
SKIP_SYNC=0
DRY_RUN=0
YES=0
POLL=60
STUB_THRESHOLD="${STUB_THRESHOLD:-5}"

LAW_DBSTR="${LAW_DBSTR:-}"
# psql and dbmate cannot parse the pgx-only pool_max_conns parameter; strip it
# the same way the Makefile does for DBMATE_URL.
PSQL_URL="$(printf '%s' "$LAW_DBSTR" | sed 's/[&?]pool_max_conns=[0-9]\{1,3\}//')"
export DBMATE_URL="$PSQL_URL"

ACTIVE_PHASES=()  # the phases this run executes, after --from, --corpus and --skip-sync
PENDING_MIGRATIONS=""  # the migration files dbmate has not applied, one a line; set by preflight
SCHEMA_DUMPED=0   # set by the migrate phase when make db-up rewrote db/schema.sql
HUSER=""          # the user name on hopper, for /scratch/$HUSER/logs and squeue -u
RUN_DIR=""        # logs/pipeline/<timestamp>: the run log and fetched job logs (not created under --dry-run)
CURRENT_PHASE=""
PHASE_START=0
PHASE_JOBS=""     # job ids submitted in the current phase, comma separated
CURRENT_JOB_ID=""
CURRENT_JOB_NAME=""
SUBMITTED_ID=""   # set by submit_job
JOB_STATE=""      # set by wait_for_job
JOB_EXIT=""       # set by wait_for_job
INTERRUPTED=0

SUMMARY_PHASE=()
SUMMARY_STATUS=()
SUMMARY_SECS=()
SUMMARY_JOBS=()

# --- Output helpers ----------------------------------------------------------

# Everything the script says goes to stderr, so functions whose stdout is
# captured with $(...) can still log.
log() {
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >&2
}

die() {
  log "ERROR: $*"
  exit 1
}

fmt_duration() {
  printf '%02d:%02d:%02d' $(( $1 / 3600 )) $(( $1 % 3600 / 60 )) $(( $1 % 60 ))
}

# Print the arguments with the connection string replaced by the literal
# $LAW_DBSTR, so command lines can be logged without the password.
redact() {
  local out="$*"
  if [[ -n "$PSQL_URL" ]]; then out=${out//"$PSQL_URL"/\$LAW_DBSTR}; fi
  if [[ -n "$LAW_DBSTR" ]]; then out=${out//"$LAW_DBSTR"/\$LAW_DBSTR}; fi
  printf '%s' "$out"
}

# Log a local command and run it, or only log it under --dry-run. Every
# state-changing local command goes through here.
run() {
  log "+ $(redact "$@")"
  if [[ $DRY_RUN -eq 1 ]]; then return 0; fi
  "$@"
}

# Terminal bell and, on macOS, a notification. Best effort: never fails.
notify() {
  local title=${1//\"/} msg=${2//\"/}
  printf '\a' 2>/dev/null >/dev/tty || true
  if command -v osascript >/dev/null 2>&1; then
    osascript -e "display notification \"$msg\" with title \"$title\"" >/dev/null 2>&1 || true
  fi
}

# Ask a yes/no question on the terminal. --yes answers it; --dry-run notes it.
confirm() {
  local ans=""
  if [[ $YES -eq 1 ]]; then log "confirmation skipped (--yes)"; return 0; fi
  if [[ $DRY_RUN -eq 1 ]]; then log "would ask for confirmation here (--yes skips it)"; return 0; fi
  { printf '%s [y/N] ' "$1" >/dev/tty && read -r ans </dev/tty; } 2>/dev/null \
    || die "no terminal to confirm on; pass --yes"
  case "$ans" in
    y|Y|yes|YES) log "confirmed" ;;
    *) die "aborted at the confirmation" ;;
  esac
}

record() {  # record PHASE STATUS SECONDS JOBS
  SUMMARY_PHASE+=("$1")
  SUMMARY_STATUS+=("$2")
  SUMMARY_SECS+=("$3")
  SUMMARY_JOBS+=("$4")
}

print_summary() {
  local i n=${#SUMMARY_PHASE[@]}
  if [[ $n -eq 0 ]]; then return 0; fi
  printf '\n%-20s %-8s %-10s %s\n' PHASE STATUS DURATION JOBS >&2
  for (( i = 0; i < n; i++ )); do
    printf '%-20s %-8s %-10s %s\n' "${SUMMARY_PHASE[$i]}" "${SUMMARY_STATUS[$i]}" \
      "$(fmt_duration "${SUMMARY_SECS[$i]}")" "${SUMMARY_JOBS[$i]}" >&2
  done
  printf '\n' >&2
}

# The command that resumes this run from the phase that was interrupted or
# failed, attaching to the Slurm job that is still running if there is one.
resume_cmd() {
  local cmd="./scripts/pipeline.sh"
  if [[ "$CORPUS" != all ]]; then cmd="$cmd --corpus $CORPUS"; fi
  # preflight, migrate and sync run whatever --from says, so a failure in one
  # of them is resumed with whatever --from and --job this run was given.
  # --from sync would truncate and detect again after a failed sync in a run
  # that had only meant to relink.
  local from="$CURRENT_PHASE" job="$CURRENT_JOB_ID"
  case "$CURRENT_PHASE" in
    ""|preflight|migrate|sync) from="$FROM"; job="$JOB_ATTACH" ;;
  esac
  if [[ -n "$from" ]]; then
    cmd="$cmd --from $from"
    if [[ -n "$job" ]]; then cmd="$cmd --job $job"; fi
  fi
  if [[ $SKIP_SYNC -eq 1 ]]; then cmd="$cmd --skip-sync"; fi
  printf '%s' "$cmd"
}

# --- Hopper ------------------------------------------------------------------

# Every remote command runs in a login shell so that LAW_DBSTR and the Slurm
# binaries come from hopper's rc files; sbatch's default --export=ALL then
# carries LAW_DBSTR into the job. The command string is single-quoted for the
# remote shell, so it must not itself contain single quotes.

# Make sure the master connection to hopper is up, opening it if not. Opening
# it prompts on the terminal for the password and the Duo push, so it needs
# one; the bell and a notification call whoever is away from it. A Slurm job
# keeps running while the prompt waits. Returns non-zero, without prompting,
# when there is no terminal, and when the sign-in fails.
ensure_master() {
  MASTER_OPENED=0
  if [[ $DRY_RUN -eq 1 ]]; then return 0; fi
  if ssh -o "ControlPath=$SSH_CONTROL" -O check "$HOPPER" 2>/dev/null; then return 0; fi
  if ! { : >/dev/tty; } 2>/dev/null; then
    log "no ssh connection to $HOPPER is open and there is no terminal to sign in on; open one first with:"
    log "  ssh -fN -o ControlMaster=yes -o ControlPersist=$SSH_PERSIST -o ControlPath='$SSH_CONTROL' $HOPPER"
    return 1
  fi
  log "+ ssh -fN -o ControlMaster=yes -o ControlPersist=$SSH_PERSIST $HOPPER"
  log "signing in to $HOPPER: enter the password and approve the Duo push when asked"
  notify "Citation pipeline" "sign in to $HOPPER in the terminal (password and Duo)"
  if ssh -fN -o ControlMaster=yes -o "ControlPersist=$SSH_PERSIST" -o "ControlPath=$SSH_CONTROL" \
       -o ConnectTimeout=30 -o ServerAliveInterval=15 -o ServerAliveCountMax=2 \
       "$HOPPER" </dev/tty >/dev/null 2>/dev/tty; then
    # The terminal, not the run log: the master backgrounds itself and would
    # otherwise hold the log's tee open for as long as it lives.
    MASTER_OPENED=1
    log "signed in to $HOPPER; later ssh connections reuse this one"
    return 0
  fi
  log "signing in to $HOPPER failed"
  return 1
}

# Log and run a remote command; under --dry-run only log it. Returns ssh's
# status (255 when the connection itself failed).
hopper() {
  log "+ ssh $HOPPER bash -lc '$1'"
  if [[ $DRY_RUN -eq 1 ]]; then return 0; fi
  # shellcheck disable=SC2029  # the remote shell is meant to expand the string
  ssh "${SSH_OPTS[@]}" "$HOPPER" "bash -lc '$1'"
}

# Run a remote command for its stdout, without logging the command line (the
# poll loop calls this every minute). Under --dry-run echoes the placeholder.
hopper_raw() {  # hopper_raw CMD PLACEHOLDER
  if [[ $DRY_RUN -eq 1 ]]; then printf '%s\n' "$2"; return 0; fi
  # shellcheck disable=SC2029
  ssh "${SSH_OPTS[@]}" "$HOPPER" "bash -lc '$1'" 2>/dev/null
}

# Log and run a remote command for its stdout.
hopper_value() {  # hopper_value CMD PLACEHOLDER
  log "+ ssh $HOPPER bash -lc '$1'"
  hopper_raw "$1" "$2"
}

# --- Slurm -------------------------------------------------------------------

# Submit a job script and set SUBMITTED_ID.
submit_job() {  # submit_job JOBNAME SCRIPT
  local name="$1" script="$2" out="" rc=0 id
  out=$(hopper_value "sbatch --parsable $script 2>&1" "DRYRUN-$name") || rc=$?
  out=$(printf '%s\n' "$out" | tail -n 1)
  if [[ $rc -ne 0 ]]; then die "sbatch failed for $name (exit $rc): $out"; fi
  id=${out%%;*}   # sbatch --parsable prints "jobid" or "jobid;cluster"
  if [[ $DRY_RUN -eq 0 && ! "$id" =~ ^[0-9]+$ ]]; then
    die "sbatch did not return a job id for $name: $out"
  fi
  log "submitted $name as job $id"
  SUBMITTED_ID="$id"
}

# The accounting state of a job once it has left the queue, as "STATE EXIT".
# Prints nothing when sacct has no record yet or the connection failed.
job_state() {
  local id="$1" out="" state exit_code
  out=$(hopper_raw "sacct -j $id -X -n -P -o State,ExitCode" "COMPLETED|0:0") || true
  out=$(printf '%s\n' "$out" | tail -n 1)
  if [[ -n "$out" ]]; then
    state=${out%%|*}
    exit_code=${out#*|}
  else
    # Accounting can lag; scontrol still knows a job for a few minutes after
    # it ends.
    out=$(hopper_raw "scontrol -o show job $id" "JobState=COMPLETED ExitCode=0:0") || true
    out=$(printf '%s\n' "$out" | tail -n 1)
    if [[ "$out" != *JobState=* ]]; then return 0; fi
    state=${out#*JobState=}
    exit_code=${out#*ExitCode=}
  fi
  state=${state%% *}   # "CANCELLED by 1234" -> CANCELLED
  exit_code=${exit_code%% *}
  printf '%s %s\n' "$state" "$exit_code"
}

# Poll until the job leaves the queue, then set JOB_STATE and JOB_EXIT from
# accounting. Transient ssh failures back off and retry; ten in a row give up
# with the job still running.
wait_for_job() {  # wait_for_job ID
  local id="$1" out="" rc consecutive=0 last="" start now last_beat delay attempt result
  start=$(date +%s)
  last_beat=$start
  log "waiting for job $id, polling squeue every ${POLL}s"
  while :; do
    rc=0
    out=$(hopper_raw "squeue -h -j $id -o %T" "") || rc=$?
    out=$(printf '%s\n' "$out" | tail -n 1)
    if [[ $rc -eq 255 ]]; then
      # The master dies when a laptop sleeps or the network drops; sign in
      # again and poll at once. A master that is still up means the failure
      # was something else, so back off as before.
      ensure_master || true
      if [[ $MASTER_OPENED -eq 1 ]]; then consecutive=0; continue; fi
      consecutive=$((consecutive + 1))
      if [[ $consecutive -ge 10 ]]; then
        die "ssh to $HOPPER failed $consecutive times in a row while waiting for job $id; it may still be running. Resume with: $(resume_cmd)"
      fi
      delay=$consecutive
      if [[ $delay -gt 4 ]]; then delay=4; fi
      log "ssh to $HOPPER failed ($consecutive in a row); retrying in $((POLL * delay))s"
      sleep $((POLL * delay))
      continue
    fi
    consecutive=0
    # Empty output, whatever the exit status, means the job is no longer
    # queued or running: squeue exits 1 with "Invalid job id" once it is gone.
    if [[ -z "$out" ]]; then break; fi
    now=$(date +%s)
    if [[ "$out" != "$last" ]]; then
      log "job $id is $out"
      last=$out
      last_beat=$now
    elif [[ $((now - last_beat)) -ge $HEARTBEAT ]]; then
      log "job $id still $out after $(fmt_duration $((now - start)))"
      last_beat=$now
    fi
    sleep "$POLL"
  done

  # sacct lags squeue by a few seconds and may still say RUNNING briefly.
  result=""
  for (( attempt = 1; attempt <= SACCT_RETRIES; attempt++ )); do
    result=$(job_state "$id")
    case "${result%% *}" in
      ""|RUNNING|COMPLETING|PENDING|SUSPENDED|REQUEUED)
        if [[ $DRY_RUN -eq 1 ]]; then break; fi
        sleep 10 ;;
      *) break ;;
    esac
  done
  case "${result%% *}" in
    ""|RUNNING|COMPLETING|PENDING|SUSPENDED|REQUEUED)
      die "no final state for job $id from sacct after $((SACCT_RETRIES * 10))s; check it on $HOPPER, then resume with: $(resume_cmd)" ;;
  esac
  JOB_STATE=${result%% *}
  JOB_EXIT=${result#* }
  log "job $id ended: $JOB_STATE (exit $JOB_EXIT) after $(fmt_duration $(( $(date +%s) - start )))"
}

# Copy the job's stderr (.log, the JSON log) and stdout (.out) from hopper's
# scratch into the run directory. The node name in the file name is unknown,
# so the remote shell expands a glob; --nodes=1 makes it match one file.
fetch_job_log() {  # fetch_job_log ID JOBNAME
  local id="$1" name="$2" ext remote local_file
  for ext in log out; do
    remote="/scratch/$HUSER/logs/$id-$name-*.$ext"
    local_file="$RUN_DIR/$id-$name.$ext"
    log "+ ssh $HOPPER bash -lc 'cat $remote' > $local_file"
    if [[ $DRY_RUN -eq 1 ]]; then continue; fi
    # shellcheck disable=SC2029
    if ! ssh "${SSH_OPTS[@]}" "$HOPPER" "bash -lc 'cat $remote'" >"$local_file" 2>/dev/null; then
      log "WARN: could not fetch $remote"
    fi
  done
}

# Require the program's "done" line at the end of its log, and report the
# numeric fields it carries (pages_processed or opinions_processed and
# citations_saved for a detector, processed for a linker).
check_done_line() {  # check_done_line FILE MARKER FIELD...
  local file="$1" marker="$2" field val summary=""
  shift 2
  if [[ $DRY_RUN -eq 1 ]]; then log "would check that $file ends with $marker"; return 0; fi
  if [[ ! -s "$file" ]]; then die "job log $file is missing or empty"; fi
  if ! tail -n 5 "$file" | grep -q -F "$marker"; then
    log "last lines of $file:"
    tail -n 20 "$file" >&2
    die "job log does not end with $marker"
  fi
  for field in "$@"; do
    val=$(grep -o "\"$field\":[0-9]*" "$file" | tail -n 1 || true)
    summary="$summary ${val:-\"$field\":?}"
  done
  log "result:$summary"
}

# Submit (or attach to) a job, wait for it, fetch its log, and check it.
run_slurm_job() {  # run_slurm_job JOBNAME SCRIPT MARKER FIELD...
  local name="$1" script="$2" marker="$3" id attempt=1
  shift 3
  if [[ -n "$JOB_ATTACH" ]]; then
    id="$JOB_ATTACH"
    JOB_ATTACH=""
    log "attaching to job $id ($name), submitted earlier"
  else
    submit_job "$name" "$script"
    id="$SUBMITTED_ID"
  fi
  while :; do
    CURRENT_JOB_ID="$id"
    CURRENT_JOB_NAME="$name"
    PHASE_JOBS="${PHASE_JOBS:+$PHASE_JOBS,}$id"
    wait_for_job "$id"
    fetch_job_log "$id" "$name"
    case "$JOB_STATE" in
      COMPLETED)
        check_done_line "$RUN_DIR/$id-$name.log" "$marker" "$@"
        notify "$name finished" "job $id completed"
        break ;;
      TIMEOUT)
        if [[ $attempt -ge 2 ]]; then
          die "job $id ($name) hit its wall time twice; see $RUN_DIR/$id-$name.log"
        fi
        log "job $id ($name) hit its wall time; resubmitting once, the program resumes from committed work"
        attempt=2
        submit_job "$name" "$script"
        id="$SUBMITTED_ID" ;;
      *)
        if [[ -s "$RUN_DIR/$id-$name.log" ]]; then
          log "last lines of $RUN_DIR/$id-$name.log:"
          tail -n 20 "$RUN_DIR/$id-$name.log" >&2
        fi
        die "job $id ($name) ended with state $JOB_STATE (exit $JOB_EXIT)" ;;
    esac
  done
  CURRENT_JOB_ID=""
  CURRENT_JOB_NAME=""
}

# --- Database ----------------------------------------------------------------

# Run a statement with a lock timeout, so a session left holding a lock on the
# table makes the run fail with a readable error instead of hanging.
psql_exec() {
  run psql "$PSQL_URL" -X -q -v ON_ERROR_STOP=1 -c "SET lock_timeout = '$LOCK_TIMEOUT'; $1"
}

# --- Phases ------------------------------------------------------------------

phase_active() {  # phase_active NAME: is NAME among the phases this run executes?
  local p
  for p in "${ACTIVE_PHASES[@]}"; do
    if [[ "$p" == "$1" ]]; then return 0; fi
  done
  return 1
}

corpus_chosen() {  # corpus_chosen NAME: is NAME among the corpora of this run?
  local c
  for c in "${CORPORA[@]}"; do
    if [[ "$c" == "$1" ]]; then return 0; fi
  done
  return 1
}

# Where make sync-hopper puts a job's script on hopper: slurm/NAME.sh lands in
# ~/legal-modernism/jobs/. The tilde is expanded by the shell there.
job_script() {  # job_script JOBNAME
  # shellcheck disable=SC2088
  printf '%s' "~/legal-modernism/jobs/$1.sh"
}

phase_preflight() {
  local tool missing="" out="" rc=0 statements="" n corpus

  for tool in git make go rsync ssh psql dbmate; do
    if ! command -v "$tool" >/dev/null 2>&1; then missing="$missing $tool"; fi
  done
  if [[ -n "$missing" ]]; then die "missing local tools:$missing"; fi

  if [[ -z "$LAW_DBSTR" ]]; then die "LAW_DBSTR is not set"; fi
  run psql "$PSQL_URL" -X -q -At -v ON_ERROR_STOP=1 -c 'select 1' >/dev/null \
    || die "cannot connect to the database with LAW_DBSTR"
  # Pending migrations are applied by the migrate phase, after the
  # confirmation below has named them. dbmate lists a pending one as "[ ] FILE".
  log "+ dbmate --env DBMATE_URL --migrations-dir db/migrations status"
  if [[ $DRY_RUN -eq 0 ]]; then
    out=$(dbmate --env DBMATE_URL --migrations-dir db/migrations status 2>&1) \
      || { printf '%s\n' "$out" | tail -n 5 >&2; die "dbmate cannot read the migration status"; }
    PENDING_MIGRATIONS=$(printf '%s\n' "$out" | sed -n 's/^\[ \] //p')
    out=""
  fi

  ensure_master || die "cannot sign in to $HOPPER"
  log "+ ssh $HOPPER true"
  if [[ $DRY_RUN -eq 0 ]]; then
    ssh "${SSH_OPTS[@]}" "$HOPPER" true || die "cannot ssh to $HOPPER"
  fi
  # shellcheck disable=SC2016  # the placeholder is meant to read as $USER
  HUSER=$(hopper_value 'id -un' '$USER') || die "cannot run a login shell on $HOPPER"
  HUSER=$(printf '%s\n' "$HUSER" | tail -n 1)
  if [[ -z "$HUSER" ]]; then die "could not learn the user name on $HOPPER"; fi
  # shellcheck disable=SC2016  # expanded on hopper, not here
  hopper 'test -n "$LAW_DBSTR"' \
    || die "LAW_DBSTR is not exported in the login shell on $HOPPER, so the jobs would not get it"
  hopper 'command -v sbatch squeue sacct >/dev/null' \
    || die "sbatch, squeue, or sacct is not on the PATH of the login shell on $HOPPER"
  hopper "mkdir -p /scratch/$HUSER/logs" || die "cannot create /scratch/$HUSER/logs on $HOPPER"

  # Refuse to submit beside any pipeline job, whichever corpus it belongs to,
  # unless the queued job is the one to attach to. Within a corpus, two
  # detectors would double the job and two linkers are correct but double the
  # read work. Across corpora the limit is the database: it allows 97
  # non-superuser connections (max_connections 100, 3 reserved), a detector
  # opens up to 64 and a linker --workers + 2 = 34, so a CAP job beside a MOML
  # job over-subscribes the server. Hence all four job names, in every mode.
  out=$(hopper_value "squeue -u $HUSER -h -n $ALL_JOBS -o \"%i %j %T\"" "") || rc=$?
  if [[ $rc -eq 255 ]]; then die "ssh to $HOPPER failed while checking the queue"; fi
  if [[ -n "$out" ]]; then
    n=$(printf '%s\n' "$out" | wc -l | tr -d ' ')
    if [[ -n "$JOB_ATTACH" && $n -eq 1 && "$out" == "$JOB_ATTACH "* ]]; then
      log "job $JOB_ATTACH is queued on $HOPPER; will attach to it: $out"
    else
      log "queued on $HOPPER: $out"
      die "a pipeline job is already queued or running on $HOPPER; refusing to submit another (pass --from PHASE --job ID to attach to it)"
    fi
  fi

  # One confirmation for everything this run will change that running it
  # again does not put back: the migrations and the truncates. It comes here
  # rather than at each step because truncate-links fires an hour into a full
  # run, when nobody may be watching the terminal. The statements and the
  # notes name each chosen corpus's tables and what rebuilding them costs.
  if [[ -n "$PENDING_MIGRATIONS" ]]; then
    statements="$statements
    make db-up, which applies:
$(printf '%s\n' "$PENDING_MIGRATIONS" | sed 's/^/      /')"
  fi
  for corpus in "${CORPORA[@]}"; do
    if phase_active truncate-citations; then
      statements="$statements
    TRUNCATE $(corpus_setting "$corpus" citations-table) CASCADE;   ($(corpus_setting "$corpus" citations-note))"
    fi
    if phase_active truncate-links; then
      statements="$statements
    TRUNCATE $(corpus_setting "$corpus" links-table);   ($(corpus_setting "$corpus" links-note))"
    fi
  done
  if [[ -n "$statements" ]]; then
    log "this run will execute against \$LAW_DBSTR:$statements"
    confirm "Proceed?"
  fi
}

# Apply the pending migrations, if there are any. make db-up also dumps
# db/schema.sql, which is then the owner's to commit: the script says so here
# and again when the run ends.
phase_migrate() {
  if [[ $DRY_RUN -eq 1 ]]; then
    log "would run make db-up if dbmate listed pending migrations"
    return 0
  fi
  if [[ -z "$PENDING_MIGRATIONS" ]]; then
    log "no migrations are pending"
    return 0
  fi
  log "applying $(printf '%s\n' "$PENDING_MIGRATIONS" | wc -l | tr -d ' ') pending migration(s)"
  run make db-up || die "make db-up failed; fix the migration, then run again"
  dbmate --env DBMATE_URL --migrations-dir db/migrations status --exit-code >/dev/null 2>&1 \
    || die "migrations are still pending after make db-up"
  PENDING_MIGRATIONS=""
  if [[ -n "$(git status --porcelain -- db/schema.sql 2>/dev/null)" ]]; then
    SCHEMA_DUMPED=1
    log "NOTE: make db-up rewrote db/schema.sql; commit it"
  fi
}

phase_sync() {
  run make sync-hopper || die "make sync-hopper failed"
}

# The truncates take every chosen corpus's table in one transaction (psql
# sends the -c string as one), so a lock that cannot be had leaves them all as
# they were.
truncate_tables() {  # truncate_tables KEY SUFFIX: KEY is citations-table or links-table
  local corpus sql=""
  for corpus in "${CORPORA[@]}"; do
    sql="$sql TRUNCATE $(corpus_setting "$corpus" "$1")$2;"
  done
  psql_exec "${sql# }"
}

phase_truncate_citations() {
  truncate_tables citations-table " CASCADE" || die "truncating citations_unlinked failed"
}

phase_truncate_links() {
  truncate_tables links-table "" || die "truncating citation_links failed"
}

phase_detect() {  # phase_detect CORPUS
  local job fields
  job=$(corpus_setting "$1" detector-job)
  fields=$(corpus_setting "$1" detector-fields)
  # shellcheck disable=SC2086  # the fields are two words on purpose
  run_slurm_job "$job" "$(job_script "$job")" "$DETECTOR_DONE" $fields
}

phase_link() {  # phase_link CORPUS
  local job
  job=$(corpus_setting "$1" linker-job)
  run_slurm_job "$job" "$(job_script "$job")" "$LINKER_DONE" processed
}

# The linkers have written the stub registry as they linked, and linked every
# citation of a reporter no source holds to its stub (issue #533). This counts
# each stub's citations across both corpora, takes the links to a stub cited
# fewer than STUB_THRESHOLD times back to no_match, and prints what is left.
phase_stubs() {
  # -s keeps make from echoing the recipe, which expands the connection string.
  run make -s db-stubs STUB_THRESHOLD="$STUB_THRESHOLD" || die "make db-stubs failed"
}

phase_maintenance() {
  run make db-maintenance || die "make db-maintenance failed"
}

# Run one phase with timing, or skip it when --from, --corpus or --skip-sync
# says so.
phase() {  # phase NAME FUNC [ARG]
  local name="$1" fn="$2" arg="${3:-}" secs
  if ! phase_active "$name"; then
    if [[ "$name" == sync && $SKIP_SYNC -eq 1 ]]; then
      log "--- $name skipped (--skip-sync): the jobs run whatever programs are on $HOPPER"
    elif [[ "$name" == sync ]]; then
      log "--- $name skipped (this run submits no job)"
    elif [[ -n "$(phase_corpus "$name")" ]] && ! corpus_chosen "$(phase_corpus "$name")"; then
      log "--- $name skipped (--corpus $CORPUS)"
    else
      log "--- $name skipped (--from $FROM)"
    fi
    record "$name" skipped 0 ""
    return 0
  fi
  CURRENT_PHASE="$name"
  PHASE_JOBS=""
  PHASE_START=$(date +%s)
  log "=== $name: begin"
  # The phases that reach hopper check the connection first: a local phase
  # before them (a migration, a truncate) may have outlasted a sleeping laptop.
  case "$name" in
    sync|detect-*|link-*) ensure_master || die "cannot sign in to $HOPPER" ;;
  esac
  if [[ -n "$arg" ]]; then "$fn" "$arg"; else "$fn"; fi
  secs=$(( $(date +%s) - PHASE_START ))
  log "=== $name: done in $(fmt_duration "$secs")"
  record "$name" ok "$secs" "$PHASE_JOBS"
  CURRENT_PHASE=""
}

run_phases() {
  local p
  for p in "${PHASES[@]}"; do
    case "$p" in
      preflight)          phase "$p" phase_preflight ;;
      migrate)            phase "$p" phase_migrate ;;
      sync)               phase "$p" phase_sync ;;
      truncate-citations) phase "$p" phase_truncate_citations ;;
      detect-*)           phase "$p" phase_detect "$(phase_corpus "$p")" ;;
      truncate-links)     phase "$p" phase_truncate_links ;;
      link-*)             phase "$p" phase_link "$(phase_corpus "$p")" ;;
      stubs)              phase "$p" phase_stubs ;;
      maintenance)        phase "$p" phase_maintenance ;;
    esac
  done
}

# --- Traps -------------------------------------------------------------------

on_interrupt() {
  INTERRUPTED=1
  trap - INT TERM HUP
  printf '\n' >&2
  log "interrupted during ${CURRENT_PHASE:-startup}"
  if [[ -n "$CURRENT_JOB_ID" ]]; then
    log "Slurm job $CURRENT_JOB_ID ($CURRENT_JOB_NAME) is still running on $HOPPER and was NOT cancelled."
    log "  watch it:   ssh $HOPPER squeue -j $CURRENT_JOB_ID"
    log "  cancel it:  ssh $HOPPER scancel $CURRENT_JOB_ID"
  fi
  log "resume with: $(resume_cmd)"
  exit 130
}

on_exit() {
  local rc=$?
  trap - EXIT
  if [[ $rc -eq 0 ]]; then
    print_summary
    if [[ $DRY_RUN -eq 1 ]]; then
      log "dry run finished; nothing was executed"
    else
      log "pipeline finished; run directory $RUN_DIR"
    fi
    if [[ $SCHEMA_DUMPED -eq 1 ]]; then
      log "NOTE: the migrate phase rewrote db/schema.sql; commit it"
    fi
    notify "Citation pipeline finished" "all phases completed"
  elif [[ $INTERRUPTED -eq 1 ]]; then
    print_summary
  else
    if [[ -n "$CURRENT_PHASE" ]]; then
      record "$CURRENT_PHASE" FAILED $(( $(date +%s) - PHASE_START )) "$PHASE_JOBS"
    fi
    print_summary
    {
      echo "=================================================================="
      echo "PIPELINE FAILED in phase: ${CURRENT_PHASE:-startup}"
      if [[ $DRY_RUN -eq 0 ]]; then echo "Run directory: $RUN_DIR"; fi
      if [[ -n "$CURRENT_JOB_ID" ]]; then
        echo "Slurm job $CURRENT_JOB_ID ($CURRENT_JOB_NAME) was not cancelled; check it with: ssh $HOPPER squeue -j $CURRENT_JOB_ID"
      fi
      if [[ $SCHEMA_DUMPED -eq 1 ]]; then
        echo "The migrate phase rewrote db/schema.sql; commit it."
      fi
      echo "Resume with:"
      echo "  $(resume_cmd)"
      echo "=================================================================="
    } >&2
    notify "Citation pipeline FAILED" "phase ${CURRENT_PHASE:-startup}"
  fi
  # Give the tee that carries this output to the run log a moment to flush;
  # bash 3.2 cannot wait on a process substitution.
  if [[ $DRY_RUN -eq 0 ]]; then sleep 1; fi
  exit "$rc"
}

# --- Command line ------------------------------------------------------------

usage() {
  cat <<EOF
usage: scripts/pipeline.sh [options]

Rebuild all citation data in one run: apply pending migrations, sync the
programs to $HOPPER, truncate the detections, run the detectors and the
linkers there for the MOML treatises and the CAP opinions, then settle the stub
cases and refresh the database. A full run takes about an hour and a half:
the MOML detector about 55 minutes, 50 of them scanning, the CAP detector
about ten, the linkers about ten and three, and the maintenance. Each corpus
is linked once: the linkers make the stub cases as they go, and the stubs
phase keeps the ones cited $STUB_THRESHOLD times or more. Run it from the
repository root, under caffeinate -i on a laptop. It asks for nothing after
the preflight, which signs in to $HOPPER and asks once before it changes
anything.

options
  --corpus NAME   which corpus to detect and link: all (the default), moml or cap
  --from PHASE    start at PHASE; earlier phases are skipped, except that
                  preflight always runs, migrate whenever migrations are
                  pending, and sync whenever the run submits a job
  --job ID        with --from detect-moml, detect-cap, link-moml or link-cap:
                  attach to Slurm job ID instead of submitting a new one
  --skip-sync     do not run make sync-hopper: the jobs run the programs
                  already on $HOPPER, whatever this checkout holds
  --dry-run       print every local and remote command; execute nothing, write nothing
  --yes, -y       skip the confirmation that guards the migrations and the
                  TRUNCATE statements
  --poll SECONDS  how often to poll squeue while a job runs (default $POLL)
  -h, --help      show this help

environment
  LAW_DBSTR       required; the write-access connection string
  STUB_THRESHOLD  passed through to make db-stubs (default $STUB_THRESHOLD)

phases, in order
  ${PHASES[*]}
  (--corpus moml skips detect-cap and link-cap and truncates only the
  treatises' tables; --corpus cap the other way round. stubs and maintenance
  are the same for every corpus: they read both ledgers.)

examples
  caffeinate -i ./scripts/pipeline.sh                the full rebuild, both corpora
  ./scripts/pipeline.sh --from truncate-links        relink both after a whitelist or linker change
  ./scripts/pipeline.sh --from link-moml             routine incremental link and maintenance
  ./scripts/pipeline.sh --from detect-moml --job 12345   reattach to a detector job already running
  caffeinate -i ./scripts/pipeline.sh --corpus cap   the CAP corpus alone, end to end
  ./scripts/pipeline.sh --corpus cap --from truncate-links   relink the CAP corpus alone

Logs land in logs/pipeline/<timestamp>/: pipeline.log for the run and the
fetched <jobid>-<jobname>.log for each Slurm job.
EOF
}

usage_error() {
  printf 'scripts/pipeline.sh: %s\n(run with --help for usage)\n' "$1" >&2
  exit 2
}

parse_args() {
  local p c found submits_job=0
  local later=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --corpus)
        if [[ $# -lt 2 ]]; then usage_error "--corpus needs a corpus name"; fi
        CORPUS="$2"; shift 2 ;;
      --corpus=*) CORPUS="${1#--corpus=}"; shift ;;
      --from)
        if [[ $# -lt 2 ]]; then usage_error "--from needs a phase name"; fi
        FROM="$2"; shift 2 ;;
      --from=*) FROM="${1#--from=}"; shift ;;
      --job)
        if [[ $# -lt 2 ]]; then usage_error "--job needs a Slurm job id"; fi
        JOB_ATTACH="$2"; shift 2 ;;
      --job=*) JOB_ATTACH="${1#--job=}"; shift ;;
      --skip-sync) SKIP_SYNC=1; shift ;;
      --dry-run) DRY_RUN=1; shift ;;
      --yes|-y) YES=1; shift ;;
      --poll)
        if [[ $# -lt 2 ]]; then usage_error "--poll needs a number of seconds"; fi
        POLL="$2"; shift 2 ;;
      --poll=*) POLL="${1#--poll=}"; shift ;;
      -h|--help) usage; exit 0 ;;
      *) usage_error "unknown argument: $1" ;;
    esac
  done

  case "$CORPUS" in
    all)      CORPORA=("${ALL_CORPORA[@]}") ;;
    moml|cap) CORPORA=("$CORPUS") ;;
    *) usage_error "unknown corpus '$CORPUS'; corpora are: all ${ALL_CORPORA[*]}" ;;
  esac

  if [[ -n "$FROM" ]]; then
    found=0
    for p in "${PHASES[@]}"; do
      if [[ "$p" == "$FROM" ]]; then found=1; fi
    done
    if [[ $found -eq 0 ]]; then usage_error "unknown phase '$FROM'; phases are: ${PHASES[*]}"; fi
    c=$(phase_corpus "$FROM")
    if [[ -n "$c" ]] && ! corpus_chosen "$c"; then
      usage_error "--from $FROM is a phase of the $c corpus, which --corpus $CORPUS leaves out"
    fi
  fi
  if [[ -n "$JOB_ATTACH" ]]; then
    if [[ ! "$JOB_ATTACH" =~ ^[0-9]+$ ]]; then usage_error "--job needs a numeric Slurm job id"; fi
    # A job belongs to a phase that submits one, which is a phase of a corpus.
    if [[ -z "$FROM" || -z "$(phase_corpus "$FROM")" ]]; then
      usage_error "--job needs --from with one of: detect-moml detect-cap link-moml link-cap"
    fi
  fi
  if [[ ! "$POLL" =~ ^[0-9]+$ || $POLL -lt 5 ]]; then usage_error "--poll needs a whole number of seconds, at least 5"; fi

  # The phases this run executes: everything from --from on, minus the phases
  # of a corpus that was not chosen. preflight and migrate always run; migrate
  # does nothing when no migration is pending. sync runs whenever a phase of a
  # corpus does, since each of those submits a job (or attaches to one, and
  # the phases after it submit theirs), unless --skip-sync says not to: the
  # programs on hopper are then the ones of this checkout, wherever --from
  # starts the run (issue #548).
  found=0
  if [[ -z "$FROM" ]]; then found=1; fi
  for p in "${PHASES[@]}"; do
    if [[ "$p" == "$FROM" ]]; then found=1; fi
    case "$p" in
      preflight|migrate|sync) continue ;;
    esac
    if [[ $found -eq 0 ]]; then continue; fi
    c=$(phase_corpus "$p")
    if [[ -n "$c" ]]; then
      if ! corpus_chosen "$c"; then continue; fi
      submits_job=1
    fi
    later+=("$p")
  done
  ACTIVE_PHASES=("${ALWAYS_PHASES[@]}")
  if [[ $submits_job -eq 1 && $SKIP_SYNC -eq 0 ]]; then ACTIVE_PHASES+=(sync); fi
  # maintenance is the last phase and belongs to no corpus, so later is never
  # empty; the test is for bash 3.2, where expanding an empty array is an
  # error under set -u.
  if [[ ${#later[@]} -gt 0 ]]; then ACTIVE_PHASES+=("${later[@]}"); fi
}

main() {
  parse_args "$@"

  RUN_DIR="$REPO_ROOT/logs/pipeline/$(date '+%Y%m%d-%H%M%S')"
  if [[ $DRY_RUN -eq 0 ]]; then
    mkdir -p "$RUN_DIR"
    exec > >(tee -a "$RUN_DIR/pipeline.log") 2>&1
  fi
  trap on_interrupt INT TERM HUP
  trap on_exit EXIT

  log "pipeline start: $0 $*"
  if [[ $DRY_RUN -eq 1 ]]; then log "DRY RUN: commands are printed, not executed"; fi
  log "repository $REPO_ROOT at $(git rev-parse --short HEAD 2>/dev/null || echo unknown) with $(git status --porcelain 2>/dev/null | wc -l | tr -d ' ') uncommitted change(s)"
  log "corpora: ${CORPORA[*]}"
  log "phases to run: ${ACTIVE_PHASES[*]}"
  run_phases
}

main "$@"
