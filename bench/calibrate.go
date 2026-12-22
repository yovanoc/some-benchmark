package main

import (
	"os"
	"strings"

	"somebenchmark/bench/internal/suite"
	"somebenchmark/bench/internal/ui"
)

// calibrate recomputes the sizes of bench-sizes.txt for this machine. The sizes are for the whole
// machine, whatever BENCH_CPU (the default of the Makefile included).
func (c *config) calibrate(names []string) error {
	os.Unsetenv("BENCH_CPU")
	for _, name := range names {
		s, err := c.open(name)
		if err != nil {
			return err
		}
		if err := s.readSizes(); err != nil {
			return err
		}
		if suite.Ladder[name] == nil {
			ui.Log("== %s: no ladder (no argument), kept", name)
			continue
		}
		ui.Log("== calibrate %s", name)
		multi, single := s.sizes.Multi, s.sizes.Single
		switch {
		case s.table == "opt":
			// Only the optimized table, which takes the size of the multi or single table (below).
		case s.sizes.SingleList == "all":
			if multi, err = s.calibrateOr("all", "eco-multi"); err != nil {
				return err
			}
			single = "-"
		default:
			if multi, err = s.calibrateOr("multi", "eco-multi"); err != nil {
				return err
			}
			if single, err = s.calibrateOr("single", "eco-single"); err != nil {
				return err
			}
		}
		// The optimized table is not calibrated: it runs on the size of the multi-thread table (of
		// the single-thread one when the algorithm has no multi-thread table), so that an optimized
		// program compares with the multi and single programs of its language on the same input.
		opt := "-"
		switch {
		case s.sizes.Opt == "-":
		case multi != "-":
			opt = multi
		default:
			opt = single
		}
		sp := func(v string) string { return strings.ReplaceAll(v, "|", " ") }
		multi, single, opt = sp(multi), sp(single), sp(opt)
		ui.Log("   -> multi: %s, single: %s, opt: %s", multi, single, opt)
		if err := suite.WriteSizes(s.sizesFile, name, suite.Sizes{Multi: multi, Single: single, SingleList: s.sizes.SingleList, Opt: opt}); err != nil {
			return err
		}
	}
	return nil
}

// calibrateOr calibrates a langage pur table, or the écosystème table that takes its size when
// the algorithm has no program in it (regexredux, zstd). The écosystème tables are not calibrated
// otherwise: they run on the sizes of the langage pur tables.
func (s *session) calibrateOr(table, eco string) (string, error) {
	size, err := s.calibrateTable(table)
	if err == nil && size == "-" {
		return s.calibrateTable(eco)
	}
	return size, err
}

// calibrateTable climbs the ladder, smallest first, until the fastest program of a table runs
// >= CALIBRATE_MS; of that size and the one before, it keeps the one whose time is closer to
// CALIBRATE_MS (as a ratio), so that a coarse step (fannkuchredux: x12) does not overshoot. A
// program more than 3x (+300 ms of start-up) slower than the fastest on a size cannot become the
// fastest: it is no longer run on the larger sizes, nor is one that fails or exceeds MAX_TIME.
// Without programs, the size is "-".
func (s *session) calibrateTable(table string) (string, error) {
	runs, err := s.runs(table)
	if err != nil || len(runs) == 0 {
		return "-", err
	}
	out := make([]bool, len(runs))
	last := make([]int64, len(runs))
	var prev, lastValid string
	var prevBest int64 = -1
	for _, size := range suite.Ladder[s.algo.Name] {
		w, err := s.workload(size)
		if err != nil {
			return "", err
		}
		var best int64 = -1
		for i, r := range runs {
			if out[i] {
				continue
			}
			if prevBest >= 0 && last[i] > 0 && last[i] > 3*prevBest+300 {
				out[i] = true // far behind the fastest: not tried on larger sizes
				continue
			}
			ms, code := s.timed(r, w, nil, s.givenLimit())
			if code != 0 {
				out[i] = true // failed or too slow: not tried on larger sizes
				continue
			}
			if ms < 1000 { // best of three for short runs
				for range 2 {
					if m, code := s.timed(r, w, nil, s.givenLimit()); code == 0 && m < ms {
						ms = m
					}
				}
			}
			last[i] = ms
			if best < 0 || ms < best {
				best = ms
			}
		}
		if best < 0 {
			ui.Log("  %s %s: fastest ? ms", table, size)
			continue
		}
		ui.Log("  %s %s: fastest %d ms", table, size, best)
		if best >= s.calibrateMS {
			if prevBest >= 0 && s.calibrateMS*s.calibrateMS < best*prevBest {
				ui.Log("  %s: %s (%d ms) is closer to %d ms than %s", table, prev, prevBest, s.calibrateMS, size)
				return prev, nil
			}
			return size, nil
		}
		lastValid, prev, prevBest = size, size, best
	}
	if lastValid == "" {
		return "", exitf(2, "no eligible program at any calibration size for %s/%s", s.algo.Name, table)
	}
	return lastValid, nil
}
