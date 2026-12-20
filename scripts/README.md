# scripts/

One-off R, Python, and SQL scripts for data manipulation and import, and
`pipeline.sh`, which is not one-off and is documented here. Three Go programs
live here too: `sidecorpus-import/`, `hathitrust-import/` (below), and `field-code-network/`, which derives
the data of chambers' Field Code network (`/viz/field-code`, issue #117) from
the research compendium of Funk and Mullen, "The Spine of American Law" (AHR
2018): `go run ./scripts/field-code-network/ --matches best_matches.csv
--figure figure-05-handedited-2.svg --out chambers/data` reduces the
compendium's best section matches to the codes and borrowings of the article's
figure 5, as its own `network-graphs.R` did, and reads each code's position
from the hand-edited SVG of the figure in the article's repository, adjusting
it by `adjustments.json` beside it (a stretch of the figure, and moves of
single codes and labels to clear overlaps, each with its reason; `--no-adjust`
keeps the figure's positions exactly); its doc comment says how. Both inputs are
in the compendium under `published/spine/compendium_zay132/`: `best_matches.csv`
in `best-section-matches.csv.zip`, and the SVG at `article/` in
`field-code-analysis.zip`.

`pipeline-replica/` builds a local replica of what the citation pipeline
reads, runs a checkout's detector and linker over the pages Claude has read,
and scores the result against Claude's readings (issue #496); it is also where
to try a migration before applying it. Its own `README.md` says how.

`hathitrust-import/` loads volumes downloaded from HathiTrust into the `moml`
tables as if they were Gale's (issue #402), as `sidecorpus-import/` did for the
eight side-corpus textbooks, with a fuller catalogue record and a row of
`moml.hathitrust_volumes` saying where each came from and which MOML volume is
the same book. Its manifest `stephen-on-pleading.json` lists the fourteen
printings of Stephen on Pleading that HathiTrust holds. HathiTrust refuses
scripted downloads of page text, so each volume is downloaded by hand: open
`https://hdl.handle.net/2027/<htid>`, log in through a member library, and
choose Download, format "Text (.zip)", range "Whole item". Put the zips in
`tmp/hathitrust/` under the names HathiTrust gives them, then

```
go run ./scripts/hathitrust-import/ --check   # read the zips, write nothing
go run ./scripts/hathitrust-import/           # import, with LAW_DBSTR set
```

A volume whose manifest entry names a MOML volume (`moml_psmid`) is another
copy of that volume's edition; after an import the program calls
`moml.prefer_hathitrust_copies()`, which makes the earliest HathiTrust copy the
edition's official one (`moml.editions.copy_of`).

It skips a volume already imported and passes over one whose zip is missing
(exiting 2), so it can be run again as downloads arrive. The new pages have no
citations until the next full detector run (`./scripts/pipeline.sh`), since the
detector only runs over every page after a truncate.

## pipeline.sh: the citation rebuild in one command

`pipeline.sh` rebuilds all citation data from a workstation with ssh access to
hopper, the HPC cluster (issue #321), in one invocation (issue #533): the
citations in the MOML treatises and those in the opinions of the Caselaw
Access Project (issue #74). Before it existed, a rebuild was five hand-offs
across two machines: sync the programs, log in to hopper, submit the
detector, notice when it finished, submit the linker, notice when it finished,
then run the local database steps. The script does all of it, waits where
waiting is needed, and fails loudly.

```
caffeinate -i ./scripts/pipeline.sh
```

Run it from the repository root. One invocation rebuilds everything, both
corpora and every database step (issue #533): it applies pending migrations,
syncs the programs, truncates, runs the two detectors and the two linkers,
settles the stub cases, and refreshes the views. It asks once, at the end of
the preflight, and for nothing after that. A full rebuild takes about an hour
and a half: the MOML detector about 55 minutes (about 50 of them scanning, on
24 CPUs of a normal-partition node), the CAP detector about ten, the MOML
linker about ten, the CAP linker a few (the first CAP run, on 2026-09-26,
scanned 1.56M opinions in 3m10s on 64 CPUs and linked 9.76M citations in
3m00s), and the maintenance a few minutes (the October 2026 runs took 12,
before `db/maintenance.sh` stopped refreshing the views over static source
data and started running the refreshes a few at a time, and before
`reporter_case_citations`, the longest refresh at over eight minutes, was
redefined to run in parallel). `caffeinate -i` keeps a laptop from sleeping;
the script survives a sleep, but the local steps after a job wait for the
laptop to wake.

Until 2026-12 a rebuild was several invocations: one for each corpus, each of
them linker, `make db-stubs`, truncate, linker again, and then a relink of
the other corpus because the stub registry they share had changed. The
linkers now make the stub cases as they link, and one query afterwards keeps
the ones cited five times or more (below), so each corpus is linked once and
one run covers both.

### What it does

| Phase | Runs | Where | Takes |
|---|---|---|---|
| `preflight` | Checks tools, database, ssh, hopper's environment, and the queue; lists the pending migrations and the truncates and asks once | local and hopper | seconds |
| `migrate` | `make db-up`, when migrations are pending; it also dumps `db/schema.sql` | local dbmate | seconds, or as long as the migrations take |
| `sync` | `make sync-hopper`: build the linux binaries, rsync them and `slurm/` to hopper, in every run that submits a job | local | under a minute |
| `truncate-citations` | `TRUNCATE moml_citations.citations_unlinked CASCADE` and `TRUNCATE opinion_citations.citations_unlinked CASCADE`, which also empty each `citation_links` | local psql | seconds |
| `detect-moml` | `sbatch` `cite-detector-moml`, wait, fetch its log | hopper | about 55 minutes, 50 of them scanning, on 24 CPUs of a normal-partition node, sized to start on a partly used node (19 minutes of scanning on 64 CPUs, which queued for hours on 2026-10-23) |
| `detect-cap` | `sbatch` `cite-detector-cap`, wait, fetch its log | hopper | about nine minutes of scanning on 24 CPUs of a normal-partition node (3m10s on 64 CPUs on 2026-09-26) |
| `truncate-links` | `TRUNCATE moml_citations.citation_links` and `TRUNCATE opinion_citations.citation_links` | local psql | seconds |
| `link-moml` | `sbatch` `cite-linker`, wait, fetch its log | hopper | about 10 minutes |
| `link-cap` | `sbatch` `cite-linker-cap`, wait, fetch its log | hopper | minutes: about 9.8M citations at 100K+ rows a second, after the lookup tables load |
| `stubs` | `make db-stubs`: count each stub's citations across both corpora and take the links to a stub cited fewer than five times back to `no_match` | local psql | a few minutes |
| `maintenance` | `make db-maintenance`: vacuum the churned tables of both corpora, refresh the materialized views that read them (`make db-maintenance-all` adds the views over static source data) | local psql | a few minutes |

`preflight` and `migrate` run in every run, and so does `sync` in every run
that submits a job, wherever `--from` starts it (issue #548): the jobs always
run the programs of the checkout the script is run from. `make sync-hopper`
sends nothing when nothing changed, and without it `--from truncate-links`
after a linker change relinked with the binaries the last full run had left
on hopper, every phase reporting `ok`. A run of `stubs` or `maintenance`
alone submits nothing and does not sync, and `--skip-sync` is for the run
that means to use what is on hopper. `--from PHASE` starts at a later
phase, and `--corpus moml` or `--corpus cap` leaves the other corpus alone:
its detector and linker are skipped and its tables are not truncated.
`stubs` and `maintenance` are the same whatever the corpus, since they read
both ledgers.

A stub case is a cite string in a reporter no source holds, cited five times
or more in the two corpora together. It is made in two steps (issue #533).
The linkers link every citation whose reporter is in no source to a stub of
its own cite, write that stub to the registry, `legalhist.stub_cases`, and
record it on the link row as `stub_candidate`. Then the `stubs` phase, with
both corpora linked, counts each candidate's citations and sets the links to
a stub cited fewer than `STUB_THRESHOLD` times (default 5) back to `no_match`,
as the linker would have left them had there been no stub. The candidate
stays on the row, so the same query links those rows again when a later run
brings the string to five. That is why there is no registry to build between
two linker passes and nothing a run of one corpus leaves stale in the other:
the stub links of both ledgers are settled by one `UPDATE` from what the
ledgers hold now. The registry keeps the row of a string below the threshold,
so it holds far more strings than are linked to; `make db-stubs` deletes only
a row nothing refers to any more (a spelling the whitelist now reads as
another reporter, a citation the detector no longer finds), never one with
curated metadata or one a reader's link points at. It changes nothing unless
both ledgers are fully linked, since the count of half a corpus would take
back links that belong; a run with `--corpus cap` on a database whose MOML
links were truncated by hand therefore leaves every stub link provisional and
says so, and the next run that finds both linked settles them.

Migrations are applied by the run. The preflight lists the pending ones in
the confirmation, the `migrate` phase runs `make db-up`, and when that
rewrote `db/schema.sql` the script says so there and again at the end: commit
the file. A migration that needs a quiet database or a hand step after it
(the first CAP migration, which locked `cap.opinions` for ten minutes and
wanted a `VACUUM` afterwards) is still better applied by hand first; the
script then finds nothing pending.

A CAP job and a MOML job must never run at the same time. The database
allows 97 non-superuser connections (`max_connections` 100, 3 reserved); a
detector opens up to 64 and a linker `--workers + 2 = 34`, so a detector of
one corpus beside a linker of the other over-subscribes the server. The
preflight refuses to submit while any of the four job names is queued or
running, whichever corpus was asked for, and it runs its own four jobs one
after another.

The database steps are the existing Makefile targets, run locally against
`LAW_DBSTR`. The Slurm jobs are the scripts in `slurm/`, unchanged. The order
and the reasons for it are in the "Pipeline run order" section of
`CLAUDE.md`.

### Prerequisites

On the workstation:

- `git`, `make`, `go`, `rsync`, `ssh`, `psql`, and `dbmate` on the `PATH`.
  The preflight names any that are missing.
- `LAW_DBSTR` set to the write-access connection string.
- An ssh config entry named `hopper`, which `make sync-hopper` uses too.
  Hopper asks for a password and a Duo push, so the preflight signs in once:
  it opens an ssh master connection (`ControlMaster`, socket
  `~/.ssh/pipeline-%C`), asking on the terminal for the password and the
  push, and every later ssh and the rsync of `make sync-hopper` reuse it with
  `BatchMode=yes`, so nothing else prompts (issue #448). The master stays up
  for an hour after its last use (`ControlPersist=1h`), so runs chained one
  after another sign in once. If it dies, for example when the laptop
  sleeps, the script asks to sign in again, with a bell and a notification,
  before the next phase that reaches hopper or while it waits on a job; the
  job keeps running on hopper meanwhile. Without a terminal (`nohup`, cron)
  it cannot ask, so open the master first:
  `ssh -fN -o ControlMaster=yes -o ControlPersist=1h -o ControlPath='~/.ssh/pipeline-%C' hopper`.
- The connection `LAW_DBSTR` names must be allowed to apply migrations and to
  truncate, as `make db-up` and the truncates always needed.

On hopper:

- `LAW_DBSTR` exported from the login shell's rc file (`~/.bash_profile` or
  what it sources). Nothing in the slurm scripts sets it: `sbatch` carries the
  submitting shell's environment into the job, and the script submits through
  a login shell so that this works. The preflight checks it.
- `sbatch`, `squeue`, and `sacct` on the login shell's `PATH`.
- `/scratch/$USER/logs`, where the slurm scripts write their output. The
  preflight creates it.

### Options

```
--corpus NAME   which corpus to detect and link: all (the default), moml or cap
--from PHASE    start at PHASE; earlier phases are skipped, except that
                preflight always runs, migrate whenever migrations are
                pending, and sync whenever the run submits a job
--job ID        with --from detect-moml, detect-cap, link-moml or link-cap:
                attach to Slurm job ID instead of submitting a new one
--skip-sync     do not run make sync-hopper: the jobs run the programs
                already on hopper, whatever this checkout holds
--dry-run       print every local and remote command; execute nothing, write nothing
--yes, -y       skip the confirmation that guards the migrations and the
                TRUNCATE statements
--poll SECONDS  how often to poll squeue while a job runs (default 60)
-h, --help      show the usage
```

`STUB_THRESHOLD` in the environment passes through to `make db-stubs`
(default 5). `--from` cannot name a phase of a corpus that `--corpus` leaves out. The
phases `detect`, `link` and `relink` of the script before issue #533 are
gone: `detect-moml` and `detect-cap`, `link-moml` and `link-cap` take their
place, and nothing is linked twice.

### Recipes

The full rebuild, after a change to a detector or its inputs:

```
caffeinate -i ./scripts/pipeline.sh
```

Relink both corpora after a whitelist or linker change, without re-detecting.
A migration that seeds the whitelist is applied by the same run:

```
./scripts/pipeline.sh --from truncate-links
```

A routine incremental link of new citations, then the stubs step, which
recounts with the new citations, and maintenance:

```
./scripts/pipeline.sh --from link-moml
```

One corpus alone, end to end or relinked:

```
caffeinate -i ./scripts/pipeline.sh --corpus cap
./scripts/pipeline.sh --corpus cap --from truncate-links
```

See what a run would do without doing any of it:

```
./scripts/pipeline.sh --dry-run
```

Reattach to a detector job that is still running after the script was
interrupted, and carry on from there:

```
./scripts/pipeline.sh --from detect-moml --job 12345
```

### The confirmation

A run that will apply a migration or truncate a table prints what it will
execute and asks once, at the end of preflight, before anything is changed.
`--yes` answers for you, for a run started from a script or left unattended
from the start. The question comes at the start rather than at each step
because `truncate-links` fires about an hour into a full run, when nobody may
be at the terminal. It names the pending migration files and the tables of
the chosen corpora, with what each costs to rebuild. A run that changes
neither (`--from link-moml` with no migration pending) does not ask. There is
no terminal to ask on under `nohup` or cron, so those runs need `--yes`.

### How it waits on hopper

After `sbatch --parsable` returns the job id, the script polls
`squeue -h -j ID -o %T` once a minute over a short ssh connection each time,
multiplexed over the master connection the preflight opened,
logging every change of state and a heartbeat every ten minutes. It does not
hold one ssh session open with `sbatch --wait`: a held session dies when the
laptop sleeps or the network blips, and the run with it. A transient ssh
failure backs off and retries; ten failures in a row give up, with the job
still running and the command to reattach printed.

When the job leaves the queue, the script reads its final state from
`sacct -j ID -X -n -P -o State,ExitCode`, retrying for a minute while
accounting catches up, and falling back to `scontrol show job` if accounting
has nothing. Then it copies the job's stderr, the JSON log, and stdout from
`/scratch/$USER/logs/` on hopper into the run directory and checks that the
log ends with the program's "done" line, reporting the counts it carries
(`pages_processed` for the MOML detector or `opinions_processed` for the CAP
one, with `citations_saved`; `processed` for either linker). The CAP
programs log the same "done" lines as the MOML ones, so the markers are
shared.

Pass or fail is the Slurm job state, not the program's exit code. The detector
exits 1 both on a real failure and on the SIGTERM that Slurm sends at the wall
time, so the exit code cannot tell the two apart; the state can (`FAILED`
against `TIMEOUT`). A job that ends `TIMEOUT` is resubmitted once, because
both programs commit as they go: the linker picks up where it stopped, and
the detector rescans every page (or opinion) from the first but inserts
nothing twice. A second timeout, or any other state, fails the run. For the
CAP detector, whose whole run is a rescan, a timeout is a reason to raise the
wall time in `slurm/cite-detector-cap.sh` rather than to resubmit unchanged.

### When it fails

The script exits non-zero and prints a banner naming the phase that failed,
the run directory, and the exact command that resumes the run, along with the
last twenty lines of the job log when a job failed. It rings the terminal
bell and, on macOS, posts a notification. The Slurm jobs also send their
usual email on start, end, and failure.

Resume with the printed `--from PHASE` command. Preflight runs again, the
skipped phases are listed, and the run picks up at the named phase. A phase
that failed partway is safe to repeat: the truncates are idempotent, the
linker skips citations already linked, the detector rescans every page but
inserts nothing twice (so a repeated `detect-moml` still costs a full run,
about 55 minutes, and `detect-cap` its whole job), `make db-stubs` changes
nothing the second time, and maintenance is maintenance. A migration that
failed is fixed and the run started again; dbmate applies each migration in a
transaction and skips the ones already recorded. The resume command carries
`--corpus` when one was given. Resuming after the detectors (`--from
truncate-links`, `--from link-moml`) does not detect again.

Ctrl-C never cancels a Slurm job. The script prints the job id, how to watch
or cancel it by hand, and the `--from PHASE --job ID` command that reattaches
to it. The same command works when the laptop was shut down mid-job and the
job has since finished: the script finds no queue entry, reads the final
state from accounting, fetches the log, and carries on.

Refusals in preflight, and what to do:

| Message | Fix |
|---|---|
| missing local tools | Install them; `dbmate` and `psql` come from Homebrew. |
| cannot connect to the database | Check `LAW_DBSTR`, the VPN, and the database host. |
| dbmate cannot read the migration status | Check that `dbmate` reaches the database: `make db-status`. |
| cannot sign in to hopper | The password was wrong or the Duo push was not approved in time; run it again. With no terminal, open the master by hand (see Prerequisites). |
| cannot ssh to hopper | Check the `hopper` ssh alias. |
| `LAW_DBSTR` is not exported in the login shell on hopper | Export it from `~/.bash_profile` on hopper. |
| a pipeline job is already queued or running | Wait for it, cancel it, or attach to it with `--from PHASE --job ID`. The check covers the jobs of both corpora, because a CAP job and a MOML job together exceed the database's connections. |

A truncate that waits more than sixty seconds for its lock fails rather than
hanging, with PostgreSQL's lock timeout error. Something else holds a lock on
the table, usually a psql or GUI session left inside a transaction; end it and
resume.

### Logs

Each run gets a directory `logs/pipeline/<timestamp>/`, ignored by git:

- `pipeline.log`, everything the run printed, with the commit, the number
  of uncommitted changes, and the corpora recorded at the top.
- `<jobid>-cite-detector-moml.log`, `<jobid>-cite-detector-cap.log`,
  `<jobid>-cite-linker.log` and `<jobid>-cite-linker-cap.log`, the JSON logs
  of the jobs, copied from hopper, one per job including resubmissions.
- The matching `.out` files, usually empty because the programs log to stderr.

Commands are logged as they run, prefixed `+`, with the connection string
shown as `$LAW_DBSTR` rather than its value.

### Why a shell script

It is glue around `make`, `psql`, `ssh`, and `sbatch`, with nothing to test in
Go; the maintainer asked for shell. It targets the bash 3.2 that ships with
macOS, like `db/maintenance.sh`: indexed arrays only, no `mapfile`, no
associative arrays. `shellcheck` passes, with the intentional findings
about strings meant for hopper's shell marked as such.
