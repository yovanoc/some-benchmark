package main

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"

	"somebenchmark/bench/internal/build"
	"somebenchmark/bench/internal/proc"
	"somebenchmark/bench/internal/suite"
	"somebenchmark/bench/internal/ui"
)

// config is the configuration of a run, from the environment (see usage).
type config struct {
	root        string
	sizesFile   string
	sel         suite.Selection
	tenorc      string
	javaOpts    []string
	nRounds     int    // rounds of the measurement: BENCH_RUNS, at least minRounds (SPEC §9.1); SMOKE: 1
	seed        uint64 // BENCH_SEED: seed of the draws of order and padding; 0: a new one per table
	table       string // multi, single, opt, eco-multi or eco-single: only that table; empty: every one
	argsSingle  string
	argsOpt     string
	maxTime     string // seconds, as given; empty: 30 times the reference (SPEC §9.1)
	timeout     time.Duration
	calibrateMS int64
	expected    string // BENCH_EXPECTED
	smoke       bool   // SMOKE: one run per program
	force       bool   // FORCE: build and measure everything again, even up to date
	quickCheck  bool   // check without the benchmark sizes (bench check-quick)

	// Set by setupCPU, then by tableCPU for each table.
	cpu      int      // BENCH_CPU of the run (the name of the results files); 0: no limit
	prefix   []string // taskset -c CPUS, before every measured program
	cpuDesc  string
	javaBase string // JAVA_TOOL_OPTIONS before setupCPU
}

func env(name, def string) string {
	if v := os.Getenv(name); v != "" {
		return v
	}
	return def
}

func loadConfig(root string) (*config, error) {
	c := &config{
		root:       root,
		sizesFile:  filepath.Join(root, suite.SizesFile),
		tenorc:     env("TENORC", "tenorc"),
		javaOpts:   strings.Fields(os.Getenv("JAVA_OPTS")),
		table:      os.Getenv("TABLE"),
		argsSingle: os.Getenv("ARGS_SINGLE"),
		argsOpt:    os.Getenv("ARGS_OPT"),
		maxTime:    os.Getenv("MAX_TIME"), // empty: the rule of SPEC §9.1 (see refFactor)
		expected:   os.Getenv("BENCH_EXPECTED"),
		smoke:      os.Getenv("SMOKE") != "" && os.Getenv("SMOKE") != "0",
		force:      os.Getenv("FORCE") != "" && os.Getenv("FORCE") != "0",
		sel:        suite.Selection{Langs: strings.Fields(os.Getenv("LANGS"))},
	}
	if c.smoke {
		// The fastest bench: same files and report, a trend rather than a precise measurement.
		c.nRounds = 1
	} else {
		n, err := strconv.Atoi(env("BENCH_RUNS", strconv.Itoa(minRounds)))
		if err != nil || n < minRounds {
			return nil, exitf(2, "BENCH_RUNS must be a number of at least %d (SPEC §9.1): %s", minRounds, os.Getenv("BENCH_RUNS"))
		}
		c.nRounds = n
	}
	if v := os.Getenv("BENCH_SEED"); v != "" {
		seed, err := strconv.ParseUint(v, 10, 64)
		if err != nil || seed == 0 {
			return nil, exitf(2, "BENCH_SEED must be a positive number: %s", v)
		}
		c.seed = seed
	}
	if f := os.Getenv("FILTER"); f != "" {
		re, err := regexp.Compile(f)
		if err != nil {
			return nil, exitf(2, "FILTER: %v", err)
		}
		c.sel.Filter = re
	}
	if c.maxTime != "" {
		secs, err := strconv.ParseFloat(c.maxTime, 64)
		if err != nil || secs <= 0 {
			return nil, exitf(2, "MAX_TIME must be a positive number of seconds: %s", c.maxTime)
		}
		c.timeout = time.Duration(secs * float64(time.Second))
	}
	// ms: calibrate keeps the smallest size on which the fastest program runs this long, so that
	// process and runtime start-up (JVM, .NET) stays small next to the measured work.
	var err error
	if c.calibrateMS, err = strconv.ParseInt(env("CALIBRATE_MS", "1000"), 10, 64); err != nil || c.calibrateMS <= 0 {
		return nil, exitf(2, "CALIBRATE_MS must be a positive number: %s", os.Getenv("CALIBRATE_MS"))
	}
	// The stack reserve of each Tenor virtual thread: 512K (the smallest accepted) in place of 1M.
	// The runtime can make part of each stack resident; the RSS and timing effects depend on the
	// target. Like GOMAXPROCS, this setting is part of the measured configuration.
	os.Setenv("TENOR_VT_STACK_RESERVE", env("TENOR_VT_STACK_RESERVE", "512K"))
	return c, nil
}

// setupCPU applies BENCH_CPU (see usage): the variables of the runtimes, and the pinning.
func (c *config) setupCPU() error {
	v := os.Getenv("BENCH_CPU")
	if v == "" {
		return nil
	}
	n, err := strconv.Atoi(v)
	if err != nil || n < 1 || v[0] == '0' || v[0] == '+' {
		return exitf(2, "BENCH_CPU must be a positive number: %s", v)
	}
	c.cpu = n
	c.javaBase = os.Getenv("JAVA_TOOL_OPTIONS")
	return c.applyCPU(n)
}

// tableCPU applies the threads SPEC §7 gives a table: one for single and eco-single, and for
// threadring, whose one task is active at a time; BENCH_CPU for the others. Without BENCH_CPU (no
// limit), nothing changes. The results keep the name of the run's BENCH_CPU (results-TABLE-cpuN),
// so that the report finds every table of the run; their .env holds the threads really used.
func (c *config) tableCPU(algo, table string) error {
	if c.cpu == 0 {
		return nil
	}
	n := c.cpu
	if table == "single" || table == "eco-single" || algo == "threadring" {
		n = 1
	}
	return c.applyCPU(n)
}

// applyCPU sets the variables of the runtimes to n threads, and pins to n physical cores.
func (c *config) applyCPU(n int) error {
	v := strconv.Itoa(n)
	for _, name := range []string{"BENCH_CPU", "OMP_NUM_THREADS", "RAYON_NUM_THREADS", "GOMAXPROCS", "TOKIO_WORKER_THREADS", "DOTNET_PROCESSOR_COUNT"} {
		os.Setenv(name, v)
	}
	java := "-XX:ActiveProcessorCount=" + v
	if c.javaBase != "" {
		java = c.javaBase + " " + java
	}
	os.Setenv("JAVA_TOOL_OPTIONS", java)
	c.prefix = nil
	if env("BENCH_PIN", "1") == "0" || !proc.Have("taskset") {
		c.cpuDesc = fmt.Sprintf(", BENCH_CPU=%d, not pinned", n)
		return nil
	}
	cpus, err := proc.Pin(n)
	if err != nil {
		return exitf(2, "cannot pin %d CPUs within the allowed affinity mask: %v", n, err)
	}
	c.prefix = []string{"taskset", "-c", cpus}
	c.cpuDesc = fmt.Sprintf(", BENCH_CPU=%d on CPUs %s", n, cpus)
	return nil
}

// build compiles every program of the algorithms.
func (c *config) build(names []string) error {
	var failed []string
	for _, name := range names {
		a, err := suite.Open(c.root, name)
		if err != nil {
			ui.Log("%s%v%s", ui.Red, err, ui.Reset)
			failed = append(failed, name)
			continue
		}
		if err := os.MkdirAll(a.Bin, 0o755); err != nil {
			return err
		}
		// The programs removed from algos/ leave the benchmarks; the others are built again only when
		// out of date (build.Builder.Fingerprint), every one with FORCE.
		known := map[string]bool{}
		for _, lang := range build.Languages {
			for _, p := range a.Programs(lang, suite.Selection{}) {
				known[p.Label] = true
			}
		}
		runs, _ := filepath.Glob(filepath.Join(a.Bin, "*.run"))
		for _, r := range runs {
			if label := strings.TrimSuffix(filepath.Base(r), ".run"); !known[label] {
				os.Remove(r)
				os.Remove(strings.TrimSuffix(r, ".run") + ".fp")
			}
		}
		ui.Log("== %s", name)
		b := &build.Builder{Root: c.root, Algo: a, Sel: c.sel, TenorC: c.tenorc, JavaOpts: c.javaOpts,
			Toolchains: toolchainLines(), Force: c.force}
		b.Build()
		failed = append(failed, b.Failed...)
	}
	if len(failed) > 0 {
		ui.Log("")
		return exitf(1, "%sFailed: %s%s", ui.Red, strings.Join(failed, " "), ui.Reset)
	}
	return nil
}
