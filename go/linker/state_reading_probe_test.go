package linker

import (
	"bufio"
	"context"
	"fmt"
	"os"
	"sort"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/lmullen/legal-modernism/go/citations"
	"github.com/stretchr/testify/require"
)

// TestStateReadingProbe finds the reporter spellings that mean another
// reporter in the opinions of one state (issue #522).
//
// A court cites its own state's reports by the shortest name that will do.
// "How." is Howard's Reports of the Supreme Court of the United States
// everywhere but in New York, where it is Howard's Practice Reports, and in
// Mississippi, where it is Howard's Mississippi Reports. The whitelist reads a
// spelling as one reporter, so in those states the citations miss: 85% of
// "How." in the New York opinions.
//
// The sample is the misses of every listed spelling in every citing state
// where most of its citations miss (db/queries/whitelist-probe-sample-cap.sql).
// Each is read as every reporter of that state, and as the reporter the
// whitelist gives it, in the way TestWhitelistProbe reads a skipped spelling:
// a reading that is right lands on the first pages of cases whose names are
// the names printed with the citations. A parallel cite is no trap. "43
// South. 100" in an Alabama opinion follows the Alabama cite of the same
// case, so read as "43 Ala. 100" it lands, if anywhere, on a case of another
// name.
//
// It writes one line for each spelling and state: the reading the whitelist
// gives and how it did, the state's reporter that did best and how it did,
// and a section, which is judgeProbe's verdict on that reporter (OWN when the
// whitelist's reading is the best there is).
//
//	LAW_PROBE_CITES     the sample, with the citing jurisdiction as its
//	                    eleventh field
//	LAW_PROBE_BASELINE  how each reporter's listed spellings link now
//	LAW_PROBE_DSN       the database the linker's tables are loaded from;
//	                    LAW_CLAUDE if unset
//	LAW_SUGGEST_OUT     the file to write
//
//	LAW_MEASURE=1 LAW_PROBE_CITES=whitelist-probe-cap-state-cites.tsv \
//	  LAW_PROBE_BASELINE=whitelist-probe-cap-baseline.tsv LAW_SUGGEST_OUT=state.tsv \
//	  go test ./go/linker/ -run StateReadingProbe -v -timeout 60m
func TestStateReadingProbe(t *testing.T) {
	if os.Getenv("LAW_MEASURE") == "" {
		t.Skip("LAW_MEASURE not set; skipping suggestion generator")
	}
	dsn := os.Getenv("LAW_PROBE_DSN")
	if dsn == "" {
		dsn = os.Getenv("LAW_CLAUDE")
	}
	require.NotEmpty(t, dsn, "LAW_MEASURE is set but neither LAW_PROBE_DSN nor LAW_CLAUDE is")
	citesPath := os.Getenv("LAW_PROBE_CITES")
	require.NotEmpty(t, citesPath, "LAW_PROBE_CITES must name the sample of citations")
	outPath := os.Getenv("LAW_SUGGEST_OUT")
	require.NotEmpty(t, outPath, "LAW_SUGGEST_OUT must name the file to write")

	ctx := context.Background()
	pool, err := pgxpool.New(ctx, dsn)
	require.NoError(t, err)
	defer pool.Close()
	tables, err := Load(ctx, citations.NewLinkerDBStore(pool))
	require.NoError(t, err)
	often := loadOftenCitedStubs(ctx, t, pool)

	// An entry to read a citation with, for every reporter: a listed spelling
	// of it where there is one, and its own row otherwise.
	entries := make(map[string]*citations.WhitelistEntry)
	byState := make(map[string][]string)
	rows, err := pool.Query(ctx, `
		SELECT reporter_standard, reporter_cap, COALESCE(jurisdiction, ''), COALESCE(single_vol, false),
		       COALESCE(cited_by_year_from, 0), COALESCE(paged_volumes, 0), COALESCE(year_start, 0)
		FROM legalhist.reporters WHERE COALESCE(type, '') <> 'statute'`)
	require.NoError(t, err)
	for rows.Next() {
		var std string
		e := &citations.WhitelistEntry{}
		require.NoError(t, rows.Scan(&std, &e.ReporterCAP, &e.Jurisdiction, &e.SingleVol, &e.CitedByYearFrom, &e.PagedVolumes, &e.YearStart))
		name := std
		e.ReporterStandard = &name
		e.UK = strings.HasPrefix(e.Jurisdiction, "uk")
		_, e.CAPDifferent = tables.diffvols[std]
		entries[std] = e
		byState[e.Jurisdiction] = append(byState[e.Jurisdiction], std)
	}
	require.NoError(t, rows.Err())
	rows.Close()
	for found, e := range tables.whitelist {
		if e.Junk || e.Statute || e.ReporterStandard == nil {
			continue
		}
		if std := *e.ReporterStandard; found == std || entries[std] == nil {
			plain := *e
			plain.Fallback, plain.FallbackAnyMiss = nil, false
			entries[std] = &plain
		}
	}
	for _, stds := range byState {
		sort.Strings(stds)
	}

	baseline := readBaseline(t, os.Getenv("LAW_PROBE_BASELINE"))
	spellings := readProbeCites(t, citesPath, true)

	type verdict struct {
		section      string
		sp           *probeSpelling
		own          string
		ownTally     probeTally
		best, second probeTally
	}
	var out []verdict
	keys := make([]string, 0, len(spellings))
	for k := range spellings {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		sp := spellings[k]
		if sp.jurisdiction == "" {
			continue
		}
		v := verdict{sp: sp}
		entry, ok := tables.whitelist[sp.name]
		if !ok {
			if e, found := tables.spellings.resolve(sp.name); found {
				entry, ok = e, true
			}
		}
		cands := make(map[string]bool)
		if ok && !entry.Junk && !entry.Statute && entry.ReporterStandard != nil {
			v.own = *entry.ReporterStandard
			cands[v.own] = true
		}
		for _, std := range byState[sp.jurisdiction] {
			cands[std] = true
		}
		var tallies []probeTally
		for std := range cands {
			e := entries[std]
			if e == nil {
				continue
			}
			how := "state"
			if std == v.own {
				how = "own"
			}
			tl := tallyReading(sp, e, std, how, tables, often)
			if std == v.own {
				v.ownTally = tl
			}
			tallies = append(tallies, tl)
		}
		sort.Slice(tallies, func(i, j int) bool {
			a, b := tallies[i], tallies[j]
			if a.verified != b.verified {
				return a.verified > b.verified
			}
			if a.excess() != b.excess() {
				return a.excess() > b.excess()
			}
			return a.std < b.std
		})
		if len(tallies) == 0 {
			continue
		}
		v.best = tallies[0]
		if len(tallies) > 1 {
			v.second = tallies[1]
		}
		if v.best.std == v.own {
			v.section = "OWN"
		} else {
			v.section = judgeProbe(v.best, v.second, baseline[v.best.std])
		}
		out = append(out, v)
	}

	f, err := os.Create(outPath)
	require.NoError(t, err)
	defer f.Close()
	w := bufio.NewWriter(f)
	defer w.Flush()
	if src := os.Getenv("LAW_PROBE_SOURCE"); src != "" {
		fmt.Fprintf(w, "# source: %s\n", src)
	}
	fmt.Fprintln(w, "# section\tmisses\treporter_found\tjurisdiction\twhitelist_reading\tits_name_agrees\tits_name_differs\tits_first_pages\tstate_reporter\tsampled\tlinked\tname_agrees\tname_differs\tstub\tfirst_pages\tby_chance\trunner_up\trunner_up_name_agrees\texample")
	sort.SliceStable(out, func(i, j int) bool {
		if out[i].section != out[j].section {
			return out[i].section < out[j].section
		}
		return out[i].sp.n > out[j].sp.n
	})
	counts := map[string][2]int{}
	for _, v := range out {
		c := counts[v.section]
		c[0]++
		c[1] += v.sp.n
		counts[v.section] = c
		ex := ""
		if len(v.sp.raws) > 0 {
			ex = v.sp.raws[0]
		}
		fmt.Fprintf(w, "%s\t%d\t%q\t%s\t%q\t%d\t%d\t%d\t%q\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%q\t%d\t%q\n",
			v.section, v.sp.n, v.sp.name, v.sp.jurisdiction, v.own, v.ownTally.verified, v.ownTally.mismatch, v.ownTally.hit,
			v.best.std, len(v.sp.cites), v.best.src, v.best.verified, v.best.mismatch, v.best.stub, v.best.hit, v.best.chance,
			v.second.std, v.second.verified, ex)
	}
	for section, c := range counts {
		t.Logf("%-18s %5d spellings in a state %9d misses", section, c[0], c[1])
	}
}
