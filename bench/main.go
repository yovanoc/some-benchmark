// Command bench builds and benchmarks the programs of algos/ (make build, check, bench, ...).
// Run it with no argument for its usage.
package main

import (
	"errors"
	"fmt"
	"os"
	"strings"

	"somebenchmark/bench/internal/suite"
	"somebenchmark/bench/internal/ui"
)

const usage = `Builds and benchmarks the programs of algos/.

  bench list                    algorithms
  bench build [ALGO...]         compile every program into ALGO/bin/ (default: every algorithm)
  bench check ALGO              run each one on args.txt/input.txt and compare to expected.txt (or
                                expected.bin), then once on the size of each table (as verify):
                                failed, wrong output, or slower than MAX_TIME
  bench check-quick ALGO        the first part of check only (args.txt/input.txt): make bench-all
                                runs it, since bench checks each output on the benchmark sizes
                                itself before measuring
  bench check-size ALGO SIZE EXPECTED
                                run each one on SIZE and compare its output to the file EXPECTED
  bench bench ALGO [SIZE]       measure every program built for ALGO (SPEC §9.1: a warmup round,
                                then BENCH_RUNS rounds, each program once per round in random order), in up to five
                                tables: the multithreaded ones on the multi-thread size, the
                                single-threaded ones on a smaller size, the optimized ones on their
                                own size (bench-sizes.txt; SIZE: size of the multi-thread table),
                                then the écosystème ones (eco-multi on the multi-thread size,
                                eco-single on the single-thread one)
  bench versions                versions of the compilers, runtimes and libraries in use (bench
                                records them with each result, in results/ALGO/results-*.toolchains)
  bench verify [ALGO...]        run every program once on each benchmark size and compare its
                                output with the reference of ALGO/expected-sha256.txt (bench does
                                the same before measuring)
  bench calibrate [ALGO...]     recompute the sizes of bench-sizes.txt for this machine
  bench duel ALGO HELD CANDIDATE
                                decide whether CANDIDATE replaces HELD, the program in place of its
                                language (SPEC §10, point 2): both measured alone, on rounds of their
                                own (§9.1), on the size of their table; the candidate wins only when
                                faster by 3 % at least with a 95 % interval of the ratio under 1.
                                Verdict printed and in ALGO/bin/duel-HELD-CANDIDATE.md; then measure
                                the table again (bench bench)
  bench foreign [ALGO...]       profile every program with perf, on the sizes of bench, and write
                                into results/ALGO/foreign.json the share of its CPU time spent in
                                libraries not written in its language (make report ranks none
                                above 50 %)

Every program compiled into ALGO/bin/ comes with ALGO/bin/LABEL.run, the command line that starts
it (without arguments); check, bench, verify, calibrate and foreign only read those files.

Environment: LANGS (languages to keep, e.g. 'tenor c rust'), FILTER (regular expression on labels,
e.g. '^(tenor|rust-7)$'), BENCH_RUNS (rounds, default and minimum 6), BENCH_SEED (seed of the
order and of the environment padding; default: a new one, recorded in the results), JAVA_OPTS, TENORC (default
tenorc), BENCH_CPU (threads of every program, see below), BENCH_PIN (0: no pinning), TABLE
(multi, single, opt, eco-multi or eco-single: only that table), ARGS_SINGLE (size of the
single-thread and eco-single tables), ARGS_OPT
(size of the optimized table), MAX_TIME (seconds; default: 30 times the trial of the reference
program, run first, or 60 s without one, per table (SPEC §9.1): slower programs are left out of a
table), CALIBRATE_MS (default 1000: wall time calibrate aims at for the fastest program of a
table), BENCH_EXPECTED (a file: the output every program of bench must print),
FORCE (1: build every program and profile every program again, even those up to date: by default a
program is built again only when its files, its toolchain or the build rules change; bench always
measures every table, after erasing the previous results of the algorithm, or of TABLE), SMOKE (1: the fastest bench, one round without warmup; same results files
and report, a trend rather than a precise measurement),
TENOR_VT_STACK_RESERVE (default 512K: stack reserve of each Tenor virtual thread, part of the
measured configuration like GOMAXPROCS; 1M for the runtime's default).

BENCH_CPU=N: every multithreaded program reads BENCH_CPU in place of its processor count; the
runtimes get the same number (OMP_NUM_THREADS, RAYON_NUM_THREADS, GOMAXPROCS, TOKIO_WORKER_THREADS,
DOTNET_PROCESSOR_COUNT, -XX:ActiveProcessorCount), and the programs run pinned to N physical cores
(one logical CPU per core, core 0 left to the system when possible; Linux, taskset). Results then
go to results/ALGO/results-{multi,single,opt,eco-multi,eco-single}-cpuN.{md,json}. The single and
eco-single tables, and every table of threadring, run on one thread and one core (SPEC §7), still
under the name -cpuN; their .env records the threads used.
`

// exitError ends bench with an exit status, after its message (none when empty).
type exitError struct {
	code int
	msg  string
}

func (e *exitError) Error() string { return e.msg }

func exitf(code int, format string, a ...any) error {
	return &exitError{code, fmt.Sprintf(format, a...)}
}

func main() {
	err := run(os.Args[1:])
	if err == nil {
		return
	}
	code := 1
	var ee *exitError
	if errors.As(err, &ee) {
		code = ee.code
	}
	if err.Error() != "" {
		ui.Log("%s", err)
	}
	os.Exit(code)
}

func run(args []string) error {
	if len(args) == 0 {
		fmt.Fprint(os.Stderr, usage)
		return &exitError{code: 2}
	}
	wd, err := os.Getwd()
	if err != nil {
		return err
	}
	root, err := suite.Root(wd)
	if err != nil {
		return exitf(2, "%v", err)
	}
	c, err := loadConfig(root)
	if err != nil {
		return err
	}
	cmd, args := args[0], args[1:]
	all := func() []string {
		if len(args) == 0 {
			return suite.Algorithms(root)
		}
		return args
	}
	switch {
	case cmd == "list":
		fmt.Println(strings.Join(suite.Algorithms(root), "\n"))
		return nil
	case cmd == "build":
		return c.build(all())
	case cmd == "check" && len(args) == 1:
		return c.check(args[0], "", "")
	case cmd == "check-quick" && len(args) == 1:
		c.quickCheck = true
		return c.check(args[0], "", "")
	case cmd == "check-size" && len(args) == 3:
		return c.check(args[0], args[1], args[2])
	case cmd == "bench" && len(args) >= 1:
		return c.bench(args[0], strings.Join(args[1:], " "))
	case cmd == "versions" && len(args) == 0:
		return printVersions()
	case cmd == "verify":
		return c.verify(all())
	case cmd == "calibrate":
		return c.calibrate(all())
	case cmd == "foreign":
		return c.foreign(all())
	case cmd == "duel" && len(args) == 3:
		return c.duel(args[0], args[1], args[2])
	}
	fmt.Fprint(os.Stderr, usage)
	return &exitError{code: 2}
}
