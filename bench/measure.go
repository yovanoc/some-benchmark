package main

import (
	"bufio"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"maps"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"slices"
	"strconv"
	"strings"

	"somebenchmark/bench/internal/ui"
)

// bench measures the programs of an algorithm (SPEC §9.1), table by table: multi (on size, or
// the size of bench-sizes.txt), single (ARGS_SINGLE) and opt (ARGS_OPT), or one table "all" of
// every langage pur program but the optimized ones; then the écosystème tables, eco-multi on the
// size of multi (or "all") and eco-single on the size of single.
func (c *config) bench(name, size string) error {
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
	if err := s.clearResults(); err != nil {
		return err
	}
	// The tables to measure, with their sizes: those TABLE keeps (multi keeps "all"), that have
	// a size and a selected program ("all" is measured whatever, and fails without a program).
	var tables [][2]string
	if s.sizes.SingleList == "all" {
		tables = append(tables, [2]string{"all", or(size, s.sizes.Multi)})
	} else {
		tables = append(tables, [2]string{"multi", or(size, s.sizes.Multi)}, [2]string{"single", or(s.argsSingle, s.sizes.Single)})
	}
	tables = append(tables, [2]string{"opt", or(s.argsOpt, s.sizes.Opt)}, [2]string{"eco-multi", or(size, s.sizes.Multi)})
	if s.sizes.SingleList != "all" {
		tables = append(tables, [2]string{"eco-single", or(s.argsSingle, s.sizes.Single)})
	}
	measured := false
	for _, t := range tables {
		table, size := t[0], t[1]
		if s.table != "" && s.table != table && !(s.table == "multi" && table == "all") {
			continue
		}
		if table != "all" {
			if runs, err := s.runs(table); size == "-" || err != nil || len(runs) == 0 {
				continue
			}
		}
		if err := s.benchTable(table, size); err != nil {
			return err
		}
		measured = true
	}
	if !measured {
		return exitf(2, "no matching program measured for %s", name)
	}
	return nil
}

// benchTable measures one table (SPEC §9.1): a trial run of each program first, which leaves out
// what fails or exceeds MAX_TIME and what prints another output than the reference of this size (a
// failure), then the rounds of the others (rounds). The results go to
// results/ALGO/results-TABLE[-cpuN].{md,json,size,slow,failed,env,model,machine,stdout-sha256,toolchains,fp},
// only when the measurement succeeds; the .fp sums up what they were measured with (programs, size,
// settings: see tableFingerprint). Every table is measured: bench erased the previous results.
func (s *session) benchTable(table, size string) error {
	w, err := s.workload(size)
	if err != nil {
		return err
	}
	if err := s.tableCPU(s.algo.Name, table); err != nil {
		return err
	}
	ui.Log("")
	ui.Log("== bench %s, %s (%s%s)", s.algo.Name, table, w.desc, s.cpuDesc)
	res := s.resultsBase(table)
	fp, err := s.tableFingerprint(table, w)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(s.algo.Results, 0o755); err != nil {
		return err
	}
	// Hyperfine may write a partial file before it fails: the results are staged in tmp.
	tmp, err := os.MkdirTemp(s.algo.Bin, ".results.")
	if err != nil {
		return err
	}
	defer os.RemoveAll(tmp)
	t, err := s.trials(table, w, tmp)
	if err != nil {
		return err
	}
	for _, f := range t.failed {
		label, reason, _ := strings.Cut(f, "\t")
		ui.Log("%sleft out (failed): %s: %s%s", ui.Red, label, reason, ui.Reset)
	}
	if len(t.slow) > 0 {
		ui.Log("%sleft out (slower than %ss): %s%s", ui.Yellow, t.maxTime, strings.Join(t.slow, " "), ui.Reset)
	}
	if len(t.measured) == 0 {
		return exitf(2, "no eligible program measured for %s", table)
	}
	m, err := s.rounds(w, t, tmp)
	if err != nil {
		return err
	}
	m.Table = table
	var optLines string
	if table == "opt" {
		m.OptCheck = s.optCheck(m)
		optLines = logOptCheck(m.OptCheck)
	}
	t.slow = append(t.slow, m.slow...)
	t.failed = append(t.failed, m.failed...)
	if len(m.Results) == 0 {
		return exitf(2, "no program of %s passed the measurement", table)
	}
	if err := m.writeJSON(filepath.Join(tmp, "run.json")); err != nil {
		return err
	}
	files := map[string]string{
		"md":   m.markdown() + optLines,
		"size": w.desc + "\n",
		// The SHA-256 of the output every measured program printed (empty: no reference yet).
		"stdout-sha256": lines(t.hash),
		"slow":          lines(t.slow...),
		"failed":        lines(t.failed...),
		"env":           s.runEnv(t.maxTime),
		"model":         cpuModel(),
		"machine":       machineInfo(),
		"toolchains":    toolchains(),
		"fp":            fp + "\n",
	}
	for ext, text := range files {
		if err := os.WriteFile(filepath.Join(tmp, "run."+ext), []byte(text), 0o644); err != nil {
			return err
		}
	}
	for _, ext := range []string{"md", "env", "size", "slow", "failed", "model", "machine", "stdout-sha256", "toolchains", "fp", "json"} {
		if err := os.Rename(filepath.Join(tmp, "run."+ext), res+"."+ext); err != nil {
			return err
		}
	}
	ui.Log("%sresults: %s.md%s", ui.Dim, s.rel(res), ui.Reset)
	return nil
}

// lines writes each non-empty value on a line of its own.
func lines(values ...string) string {
	var b strings.Builder
	for _, v := range values {
		if v != "" {
			b.WriteString(v + "\n")
		}
	}
	return b.String()
}

// runEnv is the run environment of the programs: the variables set for them, the CPUs they are
// pinned to, and maxTime, the MAX_TIME of the table (the report counts a left-out program as it).
func (s *session) runEnv(maxTime string) string {
	var b strings.Builder
	for _, v := range []string{"BENCH_CPU", "OMP_NUM_THREADS", "RAYON_NUM_THREADS", "TOKIO_WORKER_THREADS", "GOMAXPROCS",
		"DOTNET_PROCESSOR_COUNT", "JAVA_TOOL_OPTIONS", "TENOR_VT_STACK_RESERVE"} {
		if val := os.Getenv(v); val != "" {
			fmt.Fprintf(&b, "%s=%s\n", v, val)
		}
	}
	if len(s.prefix) > 0 {
		fmt.Fprintf(&b, "PIN=%s\n", strings.Join(s.prefix, " "))
	}
	fmt.Fprintf(&b, "MAX_TIME=%s\n", maxTime)
	return b.String()
}

// tableMaxTime is the MAX_TIME of a table: as given, else the one of its last bench (results .env),
// else noRefLimit.
func (s *session) tableMaxTime(table string) string {
	if s.maxTime != "" {
		return s.maxTime
	}
	b, _ := os.ReadFile(s.resultsBase(table) + ".env")
	for l := range strings.Lines(string(b)) {
		if v, ok := strings.CutPrefix(strings.TrimSpace(l), "MAX_TIME="); ok {
			if _, err := strconv.ParseFloat(v, 64); err == nil {
				return v
			}
		}
	}
	return seconds(noRefLimit)
}

// cpuModel is the model name of the processor (Linux, macOS), or nothing.
func cpuModel() string {
	if runtime.GOOS == "darwin" {
		out, err := exec.Command("sysctl", "-n", "machdep.cpu.brand_string").Output()
		if err != nil {
			return ""
		}
		return strings.TrimSpace(string(out)) + "\n"
	}
	f, err := os.Open("/proc/cpuinfo")
	if err != nil {
		return ""
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		if k, v, ok := strings.Cut(sc.Text(), ":"); ok && strings.TrimSpace(k) == "model name" {
			return strings.TrimSpace(v) + "\n"
		}
	}
	return ""
}

// resultsBase is the path of the results of a table, without extension.
func (s *session) resultsBase(table string) string {
	res := "results-" + table
	if table == "all" {
		res = "results"
	}
	if s.cpu > 0 {
		res += fmt.Sprintf("-cpu%d", s.cpu)
	}
	return filepath.Join(s.algo.Results, res)
}

// clearResults erases the previous results of the algorithm before it is measured: all of them
// (every table, every CPU budget), or with TABLE those of that table only (multi also takes
// "all"). Results of a table since removed cannot linger. The profiles of make foreign stay
// (foreignFiles): each one is checked against its fingerprint and made again only when out of date.
func (s *session) clearResults() error {
	if s.table == "" {
		entries, err := os.ReadDir(s.algo.Results)
		if err != nil {
			if os.IsNotExist(err) {
				return nil
			}
			return err
		}
		for _, e := range entries {
			if slices.Contains(foreignFiles, e.Name()) {
				continue
			}
			if err := os.RemoveAll(filepath.Join(s.algo.Results, e.Name())); err != nil {
				return err
			}
		}
		return nil
	}
	patterns := []string{"results-" + s.table + ".*", "results-" + s.table + "-cpu*"}
	if s.table == "multi" {
		patterns = append(patterns, "results.*", "results-cpu*")
	}
	for _, p := range patterns {
		files, _ := filepath.Glob(filepath.Join(s.algo.Results, p))
		for _, f := range files {
			if err := os.Remove(f); err != nil {
				return err
			}
		}
	}
	return nil
}

// measureRules is the version of the measurement rules of bench (how a program is admitted, run,
// timed and checked): increase it with a change that alters the results of a table, and every
// table is measured again. A change of messages, report or code layout leaves it alone.
const measureRules = 5

// machine describes the computer: a table measured on another one, or before a change of its
// system, is measured again (SPEC §9.1).
func machine() string {
	host, _ := os.Hostname()
	if runtime.GOOS == "darwin" { // the host name of macOS follows the network, this one does not
		host = output("scutil", "--get", "LocalHostName")
	}
	return fmt.Sprintf("host %s\nsystem %s\ncpu %s\n", strings.TrimSpace(host),
		strings.TrimSpace(output("uname", "-srm")), strings.TrimSpace(cpuModel()))
}

// tableFingerprint is the SHA-256 of what the results of a table depend on: each program (label,
// command line, build fingerprint LABEL.fp), the workload and its reference output, the settings
// of the run (CPUs, environment, MAX_TIME, rounds, SMOKE), the
// version of the measurement rules (measureRules) and the machine.
func (s *session) tableFingerprint(table string, w workload) (string, error) {
	runs, err := s.tableRuns(table)
	if err != nil {
		return "", err
	}
	h := sha256.New()
	for _, r := range runs {
		build, _ := os.ReadFile(filepath.Join(s.algo.Bin, r.Label+".fp"))
		fmt.Fprintf(h, "program %s\t%s\t%s\n", r.Label, r.Command, strings.TrimSpace(string(build)))
	}
	ref := s.reference(w.desc)
	if s.expected != "" {
		ref, _ = sha256File(s.expected)
	}
	fmt.Fprintf(h, "workload %q %q %q\nreference %s\nprefix %q\nenv %s\nrounds %d\nsmoke %v\n",
		w.args, w.input, w.desc, ref, s.prefix, s.runEnv(s.maxTimeRule()), s.nRounds, s.smoke)
	if table == "opt" {
		// The copies allowed by §5.4 decide the check of the opt programs (optCheck).
		copies := optCopies(s.root)
		for _, k := range slices.Sorted(maps.Keys(copies)) {
			if strings.HasPrefix(k, s.algo.Name+" ") {
				fmt.Fprintf(h, "copy %s\t%s\n", k, copies[k])
			}
		}
	}
	fmt.Fprintf(h, "rules %d\n%s", measureRules, machine())
	return hex.EncodeToString(h.Sum(nil)), nil
}
