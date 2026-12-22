package main

import (
	"bytes"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"somebenchmark/bench/internal/proc"
	"somebenchmark/bench/internal/ui"
)

// check runs each program once on args.txt/input.txt and compares its output to expected.txt (or
// expected.bin), then checks the benchmark sizes (checkSizes). With size and expected, it runs
// each program on that size instead, and compares its output to the file expected.
func (c *config) check(name, size, expected string) error {
	s, err := c.open(name)
	if err != nil {
		return err
	}
	if err := c.setupCPU(); err != nil {
		return err
	}
	w := workload{args: s.args, input: s.input}
	if expected == "" {
		expected = filepath.Join(s.algo.Dir, "expected.txt")
		if !exists(expected) {
			expected = filepath.Join(s.algo.Dir, "expected.bin")
		}
	} else {
		if _, err := os.ReadFile(expected); err != nil {
			return exitf(2, "missing output oracle: %s", expected)
		}
		if w, err = s.workload(size); err != nil {
			return err
		}
		ui.Log("checking benchmark workload: %s (stdin: %s)", w.desc, w.input)
	}
	if w.input == "" {
		w.input = os.DevNull
	}
	want, _ := os.ReadFile(expected)
	desc := "args: " + or(w.args, "none")
	if w.input != os.DevNull {
		desc += ", stdin: " + w.input
	}
	ui.Log("== check %s (%s%s)", name, desc, c.cpuDesc)
	runs, err := s.runs("")
	if err != nil {
		return err
	}
	if len(runs) == 0 {
		return exitf(2, "no matching program checked")
	}
	bad := false
	for _, r := range runs {
		var out bytes.Buffer
		_, code := proc.Run(append(append([]string{}, c.prefix...), r.Argv(w.args)...), w.input, &out, 120*time.Second)
		switch {
		case code != 0:
			ui.Fail(r.Label, "exit code "+strconv.Itoa(code))
			bad = true
		case bytes.Equal(out.Bytes(), want) && exists(expected):
			ui.OK(r.Label, "")
		default:
			ui.Fail(r.Label, "output differs from "+filepath.Base(expected))
			bad = true
		}
	}
	// Then the benchmark sizes, where a program may also be too slow or fail with more data.
	if size == "" && !c.quickCheck && !s.checkSizes() {
		bad = true
	}
	if bad {
		return &exitError{code: 1}
	}
	return nil
}

// verify checks the benchmark sizes of each algorithm.
func (c *config) verify(names []string) error {
	if err := c.setupCPU(); err != nil {
		return err
	}
	bad := false
	for _, name := range names {
		s, err := c.open(name)
		if err != nil {
			return err
		}
		if !s.checkSizes() {
			bad = true
		}
	}
	if bad {
		return &exitError{code: 1}
	}
	return nil
}

// checkSizes runs every program once on the size of each of its tables and compares its output
// with the reference: ✓ same output, ✗ error or other output, - slower than MAX_TIME (not a
// failure). It says whether no program failed.
func (s *session) checkSizes() bool {
	if err := s.readSizes(); err != nil {
		ui.Log("%v", err)
		return false
	}
	ok := true
	for _, t := range s.tables() {
		table, size := t[0], t[1]
		if runs, err := s.runs(table); err != nil || len(runs) == 0 {
			continue
		}
		if err := s.checkSize(table, size); err != nil {
			if err.Error() != "" {
				ui.Log("%v", err)
			}
			ok = false
		}
	}
	return ok
}

func (s *session) checkSize(table, size string) error {
	w, err := s.workload(size)
	if err != nil {
		return err
	}
	ui.Log("== check %s, %s on the benchmark size (%s%s)", s.algo.Name, table, w.desc, s.cpuDesc)
	tmp, err := os.MkdirTemp(s.algo.Bin, ".verify.")
	if err != nil {
		return err
	}
	defer os.RemoveAll(tmp)
	t, err := s.trials(table, w, tmp)
	if err != nil {
		return err
	}
	for _, r := range t.measured {
		if t.hash != "" {
			ui.OK(r.Label, "")
		} else {
			ui.Log("  ? %s (no reference output)", r.Label)
		}
	}
	for _, label := range t.slow {
		ui.Log("  %s-%s %-18s %sslower than %ss%s", ui.Yellow, ui.Reset, label, ui.Yellow, t.maxTime, ui.Reset)
	}
	for _, f := range t.failed {
		label, reason, _ := strings.Cut(f, "\t")
		ui.Fail(label, reason+" ("+w.desc+")")
	}
	if len(t.failed) > 0 {
		return &exitError{code: 1}
	}
	return nil
}

func or(s, def string) string {
	if s == "" {
		return def
	}
	return s
}
