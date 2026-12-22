package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"

	"somebenchmark/bench/internal/ui"
)

// repo makes a repository in a temporary directory, with bench-sizes.txt and the files given
// (path: content; a content starting with #! is an executable), and runs the tests in it.
func repo(t *testing.T, sizes string, files map[string]string) string {
	t.Helper()
	ui.Out = io.Discard
	root := t.TempDir()
	files["bench-sizes.txt"] = sizes
	for path, text := range files {
		p := filepath.Join(root, path)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		mode := os.FileMode(0o644)
		if strings.HasPrefix(text, "#!") {
			mode = 0o755
		}
		if err := os.WriteFile(p, []byte(text), mode); err != nil {
			t.Fatal(err)
		}
	}
	t.Chdir(root)
	root, _ = filepath.EvalSymlinks(root) // the root bench finds (macOS: /var is /private/var)
	for _, v := range []string{"BENCH_CPU", "FILTER", "LANGS", "TABLE", "ARGS_SINGLE", "ARGS_OPT", "BENCH_EXPECTED", "MAX_TIME", "BENCH_RUNS", "BENCH_SEED", "SMOKE"} {
		t.Setenv(v, "")
	}
	return root
}

// code runs bench with args and returns its exit status.
func code(args ...string) int {
	err := run(args)
	var ee *exitError
	switch {
	case err == nil:
		return 0
	case errors.As(err, &ee):
		return ee.code
	}
	return 1
}

func write(t *testing.T, path, text string) {
	t.Helper()
	if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
}

func read(t *testing.T, path string) string {
	t.Helper()
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

func TestCheck(t *testing.T) {
	root := repo(t, "demo | - | - | -\n", map[string]string{
		"algos/demo/bin/c.run":         "cat\n",
		"algos/demo/expected.txt":      "ok\r\n",
		"algos/demo/input.txt":         "ok\r\n",
		"algos/numeric/bin/c.run":      "echo\n",
		"algos/numeric/args.txt":       "1\n",
		"numeric-expected":             "10 20\n",
		"algos/demo/bin/input-200.txt": "timed\n",
		"oracle":                       "timed\n",
	})
	demo := filepath.Join(root, "algos/demo")
	if c := code("check", "demo"); c != 0 {
		t.Errorf("check: %d", c)
	}
	write(t, demo+"/input.txt", "ok\n")
	if c := code("check", "demo"); c != 1 {
		t.Errorf("CRLF mismatch: %d, want 1", c)
	}
	write(t, demo+"/input.txt", "ok\r\n")
	t.Setenv("FILTER", "^rust$")
	if c := code("check", "demo"); c != 2 {
		t.Errorf("empty selection: %d, want 2", c)
	}
	t.Setenv("FILTER", "")
	os.Remove(demo + "/expected.txt")
	write(t, demo+"/expected.bin", "\x00\xff\r\n")
	write(t, demo+"/input.txt", "\x00\xff\r\n")
	if c := code("check", "demo"); c != 0 {
		t.Errorf("binary output: %d", c)
	}
	// check-size reads the fasta input of the size, not input.txt.
	if c := code("check-size", "demo", "200", root+"/oracle"); c != 0 {
		t.Errorf("check-size: %d", c)
	}
	if c := code("check-size", "demo", "200", demo+"/expected.bin"); c != 1 {
		t.Errorf("check-size, other output: %d, want 1", c)
	}
	if c := code("check-size", "demo", "200", root+"/no-such-oracle"); c != 2 {
		t.Errorf("check-size, no oracle: %d, want 2", c)
	}
	// Nor args.txt for an algorithm of arguments.
	if c := code("check-size", "numeric", "10|20", root+"/numeric-expected"); c != 0 {
		t.Errorf("check-size, arguments: %d", c)
	}
}

// flaky prints its argument, but "wrong" from its FLAKY_AFTER-th run on (runs counted in the file
// FLAKY_COUNT): a program that passes its trial and fails during the rounds.
const flaky = `#!/bin/sh
n=$(cat "$FLAKY_COUNT" 2>/dev/null || echo 0); n=$((n+1)); echo $n >"$FLAKY_COUNT"
if [ -n "$FLAKY_AFTER" ] && [ $n -ge "$FLAKY_AFTER" ]; then echo wrong; else echo "$1"; fi
`

// benchJSON is the part of results-*.json the tests read.
type benchJSON struct {
	Metadata struct {
		Tool           string
		Seed           uint64
		Rounds, Warmup int
	}
	Results []struct {
		Name         string
		Measurements []struct {
			Round, Order int
			Pad          int                     `json:"env_pad"`
			Wall         struct{ Value float64 } `json:"time_wall_clock"`
			Mem          struct{ Value float64 } `json:"memory_peak_resident"`
		}
	}
}

func readBench(t *testing.T, path string) benchJSON {
	t.Helper()
	var b benchJSON
	if err := json.Unmarshal([]byte(read(t, path)), &b); err != nil {
		t.Fatalf("%s: %v", path, err)
	}
	return b
}

func TestBench(t *testing.T) {
	root := repo(t, "demo | 100 | 10 | go\n", map[string]string{
		"algos/demo/bin/rust.run":         "echo\n",
		"algos/demo/bin/go.run":           "echo\n",
		"algos/demo/bin/c.run":            "echo\n",
		"algos/demo/bin/rust-eco.run":     "echo\n",
		"algos/demo/bin/c-eco-single.run": "echo\n",
		"mocks/flaky":                     flaky,
	})
	bin := filepath.Join(root, "algos/demo/bin")
	res := filepath.Join(root, "results/demo") // the results, out of bin/
	os.MkdirAll(res, 0o755)
	exts := []string{"size", "slow", "model", "json", "md", "env", "stdout-sha256"}
	for _, ext := range exts {
		write(t, res+"/results-multi."+ext, "archived\n")
	}
	write(t, res+"/results-removed-cpu3.json", "archived\n") // a table since removed
	// The previous results are erased first: a failed measurement leaves none, and stops.
	for _, l := range []string{"rust", "c", "go"} {
		write(t, bin+"/"+l+".run", "false\n")
	}
	if c := code("bench", "demo"); c != 2 {
		t.Errorf("every program failed: %d, want 2", c)
	}
	if m, _ := filepath.Glob(res + "/*"); m != nil {
		t.Errorf("previous results kept: %v", m)
	}
	for _, l := range []string{"rust", "c", "go"} {
		write(t, bin+"/"+l+".run", "echo\n")
	}
	t.Setenv("BENCH_RUNS", "5")
	if c := code("bench", "demo"); c != 2 {
		t.Errorf("BENCH_RUNS under 6: %d, want 2", c)
	}
	t.Setenv("BENCH_RUNS", "")
	t.Setenv("BENCH_SEED", "7")
	if c := code("bench", "demo"); c != 0 {
		t.Fatalf("bench: %d", c)
	}
	// 6 counted rounds after a warmup one, every program once per round, in an order drawn at random.
	b := readBench(t, res+"/results-multi.json")
	if b.Metadata.Tool != "bench" || b.Metadata.Seed != 7 || b.Metadata.Rounds != 6 || b.Metadata.Warmup != 1 || len(b.Results) != 2 {
		t.Fatalf("metadata: %+v, %d programs", b.Metadata, len(b.Results))
	}
	firsts, pads := map[string]int{}, map[int]bool{}
	for _, r := range b.Results {
		if len(r.Measurements) != 6 {
			t.Errorf("%s: %d runs, want 6", r.Name, len(r.Measurements))
		}
		for i, m := range r.Measurements {
			if m.Round != i || m.Wall.Value <= 0 || m.Mem.Value <= 0 || m.Pad < 0 || m.Pad > maxPad {
				t.Errorf("%s, run %d: %+v", r.Name, i, m)
			}
			if m.Order == 0 {
				firsts[r.Name]++
			}
			pads[m.Pad] = true
		}
	}
	if len(firsts) != 2 || len(pads) < 10 {
		t.Errorf("order or padding not drawn at random: first of a round %v, %d paddings", firsts, len(pads))
	}
	for _, f := range []string{"multi.md", "single.md", "eco-multi.json", "eco-single.json", "multi.machine"} {
		if !exists(res + "/results-" + f) {
			t.Errorf("results-%s not written", f)
		}
	}
	if !strings.Contains(read(t, res+"/results-multi.md"), "6 manches (+1 d'échauffement)") {
		t.Errorf("markdown:\n%s", read(t, res+"/results-multi.md"))
	}
	if read(t, res+"/results-multi.size") != "args: 100\n" || read(t, res+"/results-single.size") != "args: 10\n" ||
		read(t, res+"/results-eco-multi.size") != "args: 100\n" || read(t, res+"/results-eco-single.size") != "args: 10\n" {
		t.Error("sizes")
	}
	if !strings.Contains(read(t, res+"/results-multi.env"), "TENOR_VT_STACK_RESERVE=512K\n") {
		t.Error("run environment")
	}
	// No program selected, or every one failed: nothing measured, nothing written.
	write(t, bin+"/rust.run", "false\n")
	t.Setenv("TABLE", "multi")
	for _, filter := range []string{"^absent$", "^rust$"} {
		t.Setenv("FILTER", filter)
		if c := code("bench", "demo"); c != 2 {
			t.Errorf("FILTER=%s: %d, want 2", filter, c)
		}
	}
	t.Setenv("FILTER", "")
	// BENCH_EXPECTED is the output of the size measured (30), not of args.txt.
	write(t, bin+"/rust.run", "echo\n")
	write(t, root+"/algos/demo/args.txt", "4\n")
	write(t, root+"/algos/demo/expected.txt", "4\n")
	write(t, root+"/timed.expected", "30\n")
	t.Setenv("BENCH_EXPECTED", root+"/algos/demo/expected.txt")
	if c := code("bench", "demo", "30"); c != 2 {
		t.Errorf("other output: %d, want 2", c)
	}
	// TABLE=multi erases only that table: the single one stays.
	if exists(res+"/results-multi.size") || !exists(res+"/results-single.size") {
		t.Error("TABLE=multi: results of multi kept, or of single erased")
	}
	t.Setenv("BENCH_EXPECTED", root+"/timed.expected")
	if c := code("bench", "demo", "30"); c != 0 {
		t.Fatalf("expected output: %d", c)
	}
	sum := sha256.Sum256([]byte("30\n"))
	if read(t, res+"/results-multi.size") != "args: 30\n" || read(t, res+"/results-multi.stdout-sha256") != hex.EncodeToString(sum[:])+"\n" {
		t.Error("results of the verified run")
	}
	// A wrong output in a round, after a right one in the trial: the program leaves the table.
	write(t, bin+"/c.run", root+"/mocks/flaky\n")
	t.Setenv("FLAKY_COUNT", root+"/flaky-count")
	t.Setenv("FLAKY_AFTER", "5")
	if c := code("bench", "demo", "30"); c != 0 {
		t.Fatalf("flaky program: %d", c)
	}
	if b := readBench(t, res+"/results-multi.json"); len(b.Results) != 1 || b.Results[0].Name != "rust" {
		t.Errorf("program with a wrong output kept: %+v", b.Results)
	}
	if f := read(t, res+"/results-multi.failed"); f != "c\toutput differs from the reference\n" {
		t.Errorf("failed: %q", f)
	}
	t.Setenv("FLAKY_AFTER", "")
	// A run without a reference output (its programs do not agree) does not keep the one of an earlier run.
	write(t, bin+"/c.run", "echo x\n")
	t.Setenv("BENCH_EXPECTED", "")
	if c := code("bench", "demo", "30"); c != 0 || read(t, res+"/results-multi.stdout-sha256") != "" {
		t.Errorf("unverified run: %d, %q", c, read(t, res+"/results-multi.stdout-sha256"))
	}
	// SMOKE: one round without warmup, into the usual results.
	t.Setenv("SMOKE", "1")
	if c := code("bench", "demo", "31"); c != 0 {
		t.Fatalf("smoke: %d", c)
	}
	if b := readBench(t, res+"/results-multi.json"); b.Metadata.Rounds != 1 || b.Metadata.Warmup != 0 || len(b.Results[0].Measurements) != 1 {
		t.Errorf("smoke: %+v", b.Metadata)
	}
	if read(t, res+"/results-multi.size") != "args: 31\n" {
		t.Error("smoke results not in the usual files")
	}
}

// TestHalfCheck: a threadring program whose time does not halve at n/2 (it prints its output
// without doing the work) is left out (SPEC §9.1).
func TestHalfCheck(t *testing.T) {
	root := repo(t, "threadring | 100 | - | all\n", map[string]string{
		"algos/threadring/bin/go.run":   "./mocks/work\n",
		"algos/threadring/bin/java.run": "./mocks/fixed\n",
		"mocks/work":                    "#!/bin/sh\nsleep $(($1/100)).$(($1%100/10))\necho done\n",
		"mocks/fixed":                   "#!/bin/sh\nsleep 0.6\necho done\n",
	})
	t.Setenv("SMOKE", "1")
	t.Setenv("BENCH_EXPECTED", "")
	if c := code("bench", "threadring", "100"); c != 0 {
		t.Fatalf("bench: %d", c)
	}
	res := filepath.Join(root, "results/threadring")
	if f := read(t, res+"/results.failed"); f != "java\t"+halfWork+"\n" {
		t.Errorf("failed: %q", f)
	}
}

func TestCalibrate(t *testing.T) {
	sizes := "pidigits | 3000 | - | all\nbinarytrees | 19 | 17 | zig-1\nnbody | - | 100000 |\n"
	root := repo(t, sizes, map[string]string{
		"algos/pidigits/bin/rust-4.run":       "false\n",
		"algos/binarytrees/bin/rust-5.run":    "true\n",
		"algos/binarytrees/bin/zig-1.run":     "false\n",
		"mocks/pidigits":                      "#!/bin/sh\n[ \"$1\" -le 1000 ]\n",
		"algos/nbody/bin/rust-eco-single.run": "./mocks/nbody\n",
		"mocks/nbody":                         "#!/bin/sh\n[ \"$1\" -le 250000 ]\n",
	})
	// A table without any program that runs: the sizes are kept.
	for _, algo := range []string{"pidigits", "binarytrees"} {
		if c := code("calibrate", algo); c != 2 {
			t.Errorf("%s: %d, want 2", algo, c)
		}
		if read(t, root+"/bench-sizes.txt") != sizes {
			t.Errorf("%s: sizes changed", algo)
		}
	}
	// Fast runs on the first two sizes of the ladder only: the larger one is kept.
	write(t, root+"/algos/pidigits/bin/rust-4.run", root+"/mocks/pidigits\n")
	if c := code("calibrate", "pidigits"); c != 0 {
		t.Fatalf("calibrate: %d", c)
	}
	if !regexp.MustCompile(`(?m)^pidigits +\| 1000 +\| - +\| all +\| -$`).MatchString(read(t, root+"/bench-sizes.txt")) {
		t.Errorf("sizes:\n%s", read(t, root+"/bench-sizes.txt"))
	}
	// Without a single program, the single size is calibrated on the eco-single ones.
	if c := code("calibrate", "nbody"); c != 0 {
		t.Fatalf("calibrate nbody: %d", c)
	}
	if !regexp.MustCompile(`(?m)^nbody +\| - +\| 250000 +\| +\| -$`).MatchString(read(t, root+"/bench-sizes.txt")) {
		t.Errorf("eco-single sizes:\n%s", read(t, root+"/bench-sizes.txt"))
	}
}

func TestBuild(t *testing.T) {
	root := repo(t, "demo | - | - | -\n", map[string]string{
		"algos/demo/single/go/main.go": "package main\n\nfunc main() { println(1) }\n",
		"algos/demo/multi/go-2/a.go":   "",
		"algos/demo/multi/go-2/b.go":   "",
	})
	t.Setenv("LANGS", "go")
	if c := code("build", "demo", "nothing"); c != 1 {
		t.Errorf("build: %d, want 1 (go-2 has two sources, nothing is no algorithm)", c)
	}
	run := read(t, root+"/algos/demo/bin/go-single.run")
	if want := root + "/algos/demo/bin/go-single\n"; run != want {
		t.Errorf("%q, want %q", run, want)
	}
	if _, err := os.Stat(root + "/algos/demo/bin/go-2.run"); err == nil {
		t.Error("go-2 built")
	}
	// Built again only when out of date: same files, nothing to do; a changed source, a new build.
	exe := root + "/algos/demo/bin/go-single"
	stamp := func() time.Time {
		fi, err := os.Stat(exe)
		if err != nil {
			t.Fatal(err)
		}
		return fi.ModTime()
	}
	before := stamp()
	time.Sleep(10 * time.Millisecond)
	code("build", "demo")
	if !stamp().Equal(before) {
		t.Error("up-to-date program built again")
	}
	write(t, root+"/algos/demo/single/go/main.go", "package main\n\nfunc main() { println(2) }\n")
	code("build", "demo")
	if stamp().Equal(before) {
		t.Error("changed program not built again")
	}
	before = stamp()
	t.Setenv("FORCE", "1")
	code("build", "demo")
	if stamp().Equal(before) {
		t.Error("FORCE did not build again")
	}
}

// The opt table measures with its programs the single and multi programs of their languages, as
// witnesses (SPEC §5.4, "Jamais plus lent"), and checks each opt program against the fastest.
func TestOptCheck(t *testing.T) {
	sleep := func(s string) string { return "#!/bin/sh\nsleep " + s + "\necho x\n" }
	root := repo(t, "demo | - | 10 | | 10\n", map[string]string{
		"algos/demo/bin/rust-single.run": "./mocks/slow\n",
		"algos/demo/bin/rust-opt.run":    "./mocks/fast\n", // faster: conforming
		"algos/demo/bin/go-single.run":   "./mocks/mid\n",
		"algos/demo/bin/go-opt.run":      "./mocks/mid\n", // as fast: not conforming
		"algos/demo/bin/zig-single.run":  "./mocks/mid\n",
		"algos/demo/bin/zig-opt.run":     "./mocks/mid\n", // as fast, but a listed copy
		"algos/demo/bin/c-opt.run":       "./mocks/mid\n", // no witness
		"algos/demo/bin/nim-single.run":  "./mocks/mid\n", // no opt program: no witness of anything
		"opt-copies.txt":                 "# ALGO LABEL: reason\ndemo zig-opt: no family gains 3 % (JOURNAL.md, opt)\n",
		"mocks/slow":                     sleep("0.3"),
		"mocks/mid":                      sleep("0.2"),
		"mocks/fast":                     sleep("0.1"),
	})
	t.Setenv("SMOKE", "1")
	t.Setenv("TABLE", "opt")
	t.Setenv("FILTER", "^rust-opt$|^go-opt$|^zig-opt$|^c-opt$") // the witnesses are measured whatever
	if c := code("bench", "demo"); c != 0 {
		t.Fatalf("bench: %d", c)
	}
	var doc struct {
		Metadata struct {
			Witnesses []string     `json:"witnesses"`
			OptCheck  []optVerdict `json:"opt_check"`
		} `json:"metadata"`
	}
	if err := json.Unmarshal([]byte(read(t, root+"/results/demo/results-opt.json")), &doc); err != nil {
		t.Fatal(err)
	}
	w := slices.Sorted(slices.Values(doc.Metadata.Witnesses))
	if !slices.Equal(w, []string{"go-single", "rust-single", "zig-single"}) {
		t.Errorf("witnesses %v", w)
	}
	got := map[string]optVerdict{}
	for _, v := range doc.Metadata.OptCheck {
		got[v.Program] = v
	}
	for label, want := range map[string]string{"rust-opt": "faster", "go-opt": "not-faster", "zig-opt": "copy", "c-opt": "no-witness"} {
		if got[label].Status != want {
			t.Errorf("%s: %+v, want %s", label, got[label], want)
		}
	}
	if v := got["rust-opt"]; v.Witness != "rust-single" || v.Ratio > 0.5 || v.High >= 1 {
		t.Errorf("rust-opt: %+v", v)
	}
	if md := read(t, root+"/results/demo/results-opt.md"); !strings.Contains(md, "`rust-single` (témoin, non classé)") || !strings.Contains(md, "non conforme") {
		t.Errorf("markdown:\n%s", md)
	}
}

// duel measures a candidate against the program in place on rounds of their own (SPEC §10,
// point 2): the candidate wins only when faster and not tied.
func TestDuel(t *testing.T) {
	sleep := func(s string) string { return "#!/bin/sh\nsleep " + s + "\necho x\n" }
	root := repo(t, "demo | 10 | 10 | |\n", map[string]string{
		"algos/demo/bin/rust.run":     "./mocks/slow\n",
		"algos/demo/bin/rust-2.run":   "./mocks/fast\n",
		"algos/demo/bin/go.run":       "./mocks/fast\n",
		"algos/demo/bin/go-2.run":     "./mocks/fast\n",
		"algos/demo/bin/c.run":        "false\n",
		"algos/demo/bin/c-2.run":      "./mocks/fast\n",
		"algos/demo/bin/c-single.run": "./mocks/fast\n",
		"mocks/slow":                  sleep("0.2"),
		"mocks/fast":                  sleep("0.1"),
	})
	t.Setenv("SMOKE", "1")
	for held, want := range map[string]string{"rust": "the candidate is faster: it replaces rust", "go": "tied", "c": "no verdict: the program in place was left out"} {
		if c := code("duel", "demo", held, held+"-2"); c != 0 {
			t.Fatalf("duel %s: %d", held, c)
		}
		if out := read(t, root+"/algos/demo/bin/duel-"+held+"-"+held+"-2.md"); !strings.Contains(out, "Verdict: "+want) {
			t.Errorf("duel %s:\n%s", held, out)
		}
	}
	if c := code("duel", "demo", "c-single", "c-2"); c != 2 {
		t.Errorf("duel across tables: exit status %d, want 2", c)
	}
}
