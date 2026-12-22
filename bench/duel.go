package main

import (
	"fmt"
	"math/rand/v2"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"somebenchmark/bench/internal/ui"
)

// duelTie is the gap under which two programs are tied (SPEC §10, point 4: 3 %).
const duelTie = 0.03

// duel decides between the program in place, held, and a candidate to replace it (SPEC §8, "Effort
// égal", and §10, point 2): both are measured alone, on a series of rounds of their own, with the
// protocol of §9.1 (trial, warmup, BENCH_RUNS rounds in random order, checked outputs), on the size
// of the table they share. The candidate replaces the program in place only when it is faster and
// not tied with it: a gap of 3 % at least, and a 95 % confidence interval of the ratio (bootstrap of
// the rounds, kept together) that does not contain 1. Choosing on these rounds and publishing others
// keeps the luck of one series out of the table: once decided, the table is measured again (make
// bench). The verdict is printed and written into ALGO/bin/duel-HELD-CANDIDATE.md (not committed).
func (c *config) duel(name, held, cand string) error {
	if held == cand {
		return exitf(2, "duel: the program in place and the candidate are the same: %s", held)
	}
	s, err := c.open(name)
	if err != nil {
		return err
	}
	if err := c.setupCPU(); err != nil {
		return err
	}
	if err := s.readSizes(); err != nil {
		return err
	}
	var table, size string
	for _, t := range s.sizes.Tables() {
		if s.sizes.In(t[0], held) && s.sizes.In(t[0], cand) {
			table, size = t[0], t[1]
			break
		}
	}
	if table == "" || size == "-" {
		return exitf(2, "duel: %s and %s are not in one table of %s", held, cand, name)
	}
	s.sel.Filter = regexp.MustCompile("^(" + regexp.QuoteMeta(held) + "|" + regexp.QuoteMeta(cand) + ")$")
	s.sel.Langs = nil
	s.duelOnly = true
	if runs, err := s.tableRuns(table); err != nil || len(runs) != 2 {
		return exitf(2, "duel: %s and %s must both be built (make build ALGO=%s)", held, cand, name)
	}
	w, err := s.workload(size)
	if err != nil {
		return err
	}
	if err := s.tableCPU(name, table); err != nil {
		return err
	}
	ui.Log("")
	ui.Log("== duel %s, %s: %s (in place) against %s (candidate) (%s%s)", name, table, held, cand, w.desc, s.cpuDesc)
	tmp, err := os.MkdirTemp(s.algo.Bin, ".duel.")
	if err != nil {
		return err
	}
	defer os.RemoveAll(tmp)
	t, err := s.trials(table, w, tmp)
	if err != nil {
		return err
	}
	var out []string
	if len(t.measured) == 2 {
		m, err := s.rounds(w, t, tmp)
		if err != nil {
			return err
		}
		t.slow = append(t.slow, m.slow...)
		t.failed = append(t.failed, m.failed...)
		if len(m.Results) == 2 {
			out = duelVerdict(m, held, cand)
		}
	}
	if out == nil {
		left := append(append([]string{}, t.slow...), t.failed...)
		verdict := "the program in place stays: the candidate was left out"
		for _, l := range left {
			if strings.HasPrefix(l, held) && (len(l) == len(held) || l[len(held)] == '\t') {
				verdict = "no verdict: the program in place was left out; mend it, or measure the candidate in the table (make bench)"
			}
		}
		out = []string{"Left out: " + strings.Join(left, "; "), "Verdict: " + verdict}
	}
	for _, l := range out {
		ui.Log("%s", l)
	}
	file := filepath.Join(s.algo.Bin, "duel-"+held+"-"+cand+".md")
	return os.WriteFile(file, []byte(fmt.Sprintf("# duel %s, %s table, %s\n\n%s\n", name, table, w.desc, strings.Join(out, "\n\n"))), 0o644)
}

// duelVerdict compares the candidate with the program in place on the rounds of m.
func duelVerdict(m *measurement, held, cand string) []string {
	wall := map[string]map[int]float64{}
	med := map[string]float64{}
	for _, p := range m.Results {
		wall[p.run.Label] = map[int]float64{}
		var v []float64
		for _, r := range p.runs {
			wall[p.run.Label][r.Round] = r.Wall.Seconds()
			v = append(v, r.Wall.Seconds())
		}
		med[p.run.Label] = median(v)
	}
	ratio := med[cand] / med[held]
	lo, hi := bootRatio(wall[cand], wall[held], rand.New(rand.NewPCG(m.Seed, 0xd0e1)))
	gap := max(ratio, 1/ratio) - 1
	var verdict string
	switch {
	case gap < duelTie:
		verdict = fmt.Sprintf("tied (gap %.1f %% < 3 %%): the program in place stays", 100*gap)
	case lo <= 1 && hi >= 1:
		verdict = "tied (the confidence interval contains 1): the program in place stays"
	case ratio < 1:
		verdict = fmt.Sprintf("the candidate is faster: it replaces %s (move it into its place, then make bench ALGO=... TABLE=... to measure the table again)", held)
	default:
		verdict = "the candidate is slower: the program in place stays"
	}
	return []string{
		fmt.Sprintf("%d rounds (+%d warmup), seed %d.", m.Rounds, m.Warmup, m.Seed),
		fmt.Sprintf("%s (in place): median %.4f s; %s (candidate): median %.4f s.", held, med[held], cand, med[cand]),
		fmt.Sprintf("Ratio candidate / in place: %.3f, 95 %% CI %.3f – %.3f (bootstrap of the rounds).", ratio, lo, hi),
		"Verdict: " + verdict,
	}
}
