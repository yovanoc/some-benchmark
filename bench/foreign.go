package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"maps"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	"somebenchmark/bench/internal/build"
	"somebenchmark/bench/internal/foreign"
	"somebenchmark/bench/internal/suite"
	"somebenchmark/bench/internal/ui"
)

// foreign profiles every program of the algorithms with perf, on the sizes and with the pinning of
// bench, and writes into results/ALGO/foreign.json the share of its CPU time (every thread and child
// process) spent in libraries of other languages.
func (c *config) foreign(names []string) error {
	if _, err := exec.LookPath("perf"); err != nil {
		return exitf(2, "perf not found")
	}
	if err := c.setupCPU(); err != nil {
		return err
	}
	for _, name := range names {
		if name == startupAlgo {
			continue // nothing to profile: no library, a few milliseconds
		}
		s, err := c.open(name)
		if err != nil {
			return err
		}
		if err := s.readSizes(); err != nil {
			return err
		}
		if err := os.MkdirAll(s.algo.Results, 0o755); err != nil {
			return err
		}
		var lines bytes.Buffer // one JSON line {label: profile} a program
		fps := s.foreignFingerprints()
		for _, t := range s.tables() {
			if err := s.foreignTable(&lines, fps, t[0], t[1]); err != nil {
				return err
			}
		}
		if err := foreign.Merge(&lines, filepath.Join(s.algo.Results, "foreign.json"), os.Stderr); err != nil {
			return err
		}
		// The profiles survive bench (clearResults): drop those of programs since removed from algos/.
		known := map[string]bool{}
		for _, lang := range build.Languages {
			for _, p := range s.algo.Programs(lang, suite.Selection{}) {
				known[p.Label] = true
			}
		}
		maps.DeleteFunc(fps, func(label, _ string) bool { return !known[label] })
		if err := foreign.Prune(filepath.Join(s.algo.Results, "foreign.json"), known); err != nil {
			return err
		}
		if err := writeJSON(filepath.Join(s.algo.Results, "foreign-fp.json"), fps); err != nil {
			return err
		}
	}
	return nil
}

// foreignFingerprints reads results/ALGO/foreign-fp.json: for each program of foreign.json, the
// fingerprint of what its profile was made from (see foreignTable). Without foreign.json, none.
func (s *session) foreignFingerprints() map[string]string {
	fps, profiled := map[string]string{}, map[string]json.RawMessage{}
	b, err := os.ReadFile(filepath.Join(s.algo.Results, "foreign.json"))
	if err != nil || json.Unmarshal(b, &profiled) != nil {
		return fps
	}
	b, _ = os.ReadFile(filepath.Join(s.algo.Results, "foreign-fp.json"))
	json.Unmarshal(b, &fps)
	for label, fp := range fps {
		if _, ok := profiled[label]; !ok && !strings.HasPrefix(fp, leftOut) {
			delete(fps, label)
		}
	}
	return fps
}

// foreignFiles are the files of results/ALGO written by make foreign: bench keeps them when it
// erases the previous results of an algorithm (clearResults), so that only the programs whose
// profile is out of date are profiled again.
var foreignFiles = []string{"foreign.json", "foreign-fp.json"}

// leftOut marks in foreign-fp.json a program that failed or exceeded MAX_TIME under perf: it is
// not tried again (MAX_TIME each time) until something changes.
const leftOut = "left-out:"

func writeJSON(path string, v any) error {
	b, err := json.MarshalIndent(v, "", " ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(b, '\n'), 0o644)
}

// foreignTable profiles each program of a table, one run sampled at 2999 Hz. The share of foreign
// libraries depends on the binary and the workload, not on the moment: a program whose binary
// (LABEL.fp), command line, workload, settings and classification rules are those of its last
// profile (fps) is not profiled again, unless FORCE. The time limit (MAX_TIME of the table) is
// left out of the fingerprint: 30 times the trial of the reference, it changes with every bench,
// and it does not change a profile.
func (s *session) foreignTable(lines *bytes.Buffer, fps map[string]string, table, size string) error {
	w, err := s.workload(size)
	if err != nil {
		return err
	}
	if err := s.tableCPU(s.algo.Name, table); err != nil {
		return err
	}
	ui.Log("== foreign %s, %s (%s%s)", s.algo.Name, table, w.desc, s.cpuDesc)
	data, err := os.CreateTemp(s.algo.Bin, ".perf.")
	if err != nil {
		return err
	}
	data.Close()
	defer os.Remove(data.Name())
	limit := s.tableMaxTime(table) // MAX_TIME of the table, as its last bench set it
	runs, err := s.runs(table)
	if err != nil {
		return err
	}
	for _, r := range runs {
		built, _ := os.ReadFile(filepath.Join(s.algo.Bin, r.Label+".fp"))
		sum := sha256.Sum256(fmt.Appendf(nil, "%s\n%s\n%q %q %q\n%q\n%s", strings.TrimSpace(string(built)), r.Command,
			w.args, w.input, w.desc, s.prefix, foreign.Rules()))
		fp := hex.EncodeToString(sum[:])
		if !s.force && (fps[r.Label] == fp || fps[r.Label] == leftOut+fp) {
			ui.Log("%s%s: à jour%s", ui.Dim, r.Label, ui.Reset)
			continue
		}
		delete(fps, r.Label)
		argv := r.Argv(w.args)
		exe := argv[0]
		if !strings.Contains(exe, "/") {
			if p, err := exec.LookPath(exe); err == nil {
				exe = p
			}
		}
		perf := append([]string{"record", "-q", "-F", "2999", "-o", data.Name(), "--"}, s.prefix...)
		perf = append(append(perf, "timeout", limit), argv...)
		in, err := os.Open(w.input)
		if err != nil {
			return err
		}
		cmd := exec.Command("perf", perf...)
		cmd.Stdin = in
		err = cmd.Run()
		in.Close()
		if err != nil {
			ui.Log("%s%s: left out (failed or slower than %ss)%s", ui.Yellow, r.Label, limit, ui.Reset)
			fps[r.Label] = leftOut + fp
			continue
		}
		if err := foreign.Profile(lines, r.Label, data.Name(), exe); err != nil {
			ui.Log("%s: perf report failed: %v", r.Label, err)
			continue
		}
		fps[r.Label] = fp
	}
	return nil
}
