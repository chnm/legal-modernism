# Cross-compilation Makefile for Go binaries
# Targets: darwin/arm64 (ARM Mac) and linux/amd64 (HPC cluster)
# Run: make -j binaries

BINARIES = adj2edge cap-import cite-detector-moml cite-detector-cap cite-linker cite-linker-cap lm-diagnostic
BIN_DIR = bin

DARWIN_TARGETS = $(foreach bin,$(BINARIES),$(BIN_DIR)/darwin-arm64/$(bin))
LINUX_TARGETS = $(foreach bin,$(BINARIES),$(BIN_DIR)/linux-amd64/$(bin))

.PHONY: binaries clean test vet sync-hopper db-up db-down db-status db-schema db-stubs db-maintenance db-maintenance-all chambers

binaries: $(DARWIN_TARGETS) $(LINUX_TARGETS)

$(BIN_DIR)/darwin-arm64/%: FORCE
	@mkdir -p $(dir $@)
	CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 go build -trimpath -ldflags '-s -w' -o $@ ./$*

$(BIN_DIR)/linux-amd64/%: FORCE
	@mkdir -p $(dir $@)
	CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags '-s -w' -o $@ ./$*

FORCE:

test:
	go test ./...

vet:
	go vet ./...

clean:
	rm -rf $(BIN_DIR)/*

sync-hopper: $(LINUX_TARGETS)
	rsync --delete --checksum -avz --itemize-changes $(BIN_DIR)/linux-amd64/ hopper:~/legal-modernism/bin/
	rsync --delete --checksum -avz --itemize-changes slurm/ hopper:~/legal-modernism/jobs/

# Strip pool_max_conns from the connection string since dbmate doesn't support it
DBMATE_URL := $(shell echo "$(LAW_DBSTR)" | sed 's/[&?]pool_max_conns=[0-9]\{1,3\}//')
export DBMATE_URL

db-up:
	dbmate --env DBMATE_URL --migrations-dir db/migrations up

db-down:
	dbmate --env DBMATE_URL --migrations-dir db/migrations down

db-status:
	dbmate --env DBMATE_URL --migrations-dir db/migrations status

db-schema:
	dbmate --env DBMATE_URL dump

# A cite string must be cited this many times across the two corpora to be a
# stub case. See db/queries/stub-case-threshold.sql for how it was sized.
STUB_THRESHOLD ?= 5

# Settle the stub cases once both linkers have finished (issue #533). The
# linkers make a stub for every citation of a reporter no source holds, as
# they link; this takes the links to a stub cited fewer than STUB_THRESHOLD
# times back to no_match (and links them again if the count has since reached
# it), deletes the registry rows nothing refers to, and reports. There is
# nothing to relink after it. Uses LAW_DBSTR directly (needs write access). It
# changes nothing while either ledger is only partly linked.
db-stubs:
	psql "$(DBMATE_URL)" -X -v ON_ERROR_STOP=1 -v threshold=$(STUB_THRESHOLD) -f db/stub_cases.sql

# Post-linker maintenance: vacuum/analyze the tables the pipeline writes, then
# refresh the materialized views that read them, in dependency order, a few at
# a time. Uses LAW_DBSTR directly (needs write access). db-maintenance-all also
# refreshes the views over static source data (CAP, FreeLaw, the MOML page
# text), which only a reimport of a corpus changes.
db-maintenance:
	./db/maintenance.sh

db-maintenance-all:
	./db/maintenance.sh --all

chambers:
	cd ./chambers && go run github.com/air-verse/air
