package main

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"time"

	"somebenchmark/bench/internal/proc"
	"somebenchmark/bench/internal/suite"
	"somebenchmark/bench/internal/ui"
)

// session is the run of one command on one algorithm, whose programs are built.
type session struct {
	*config
	algo  *suite.Algo
	input string // ALGO/input.txt; empty: the programs read nothing
	args  string // ALGO/args.txt
	// duelOnly: the programs of the selection only, without the witnesses of the opt table (duel).
	duelOnly bool
	sizes    suite.Sizes
}

func (c *config) open(name string) (*session, error) {
	if name == "" {
		return nil, exitf(2, "algorithm missing (make bench ALGO=fasta)")
	}
	a, err := suite.Open(c.root, name)
	if err != nil {
		return nil, exitf(2, "%v", err)
	}
	if !a.Built() {
		return nil, exitf(2, "nothing built for %s: run make build ALGO=%s", name, name)
	}
	s := &session{config: c, algo: a}
	if p := filepath.Join(a.Dir, "input.txt"); exists(p) {
		s.input = p
	}
	if b, err := os.ReadFile(filepath.Join(a.Dir, "args.txt")); err == nil {
		s.args = strings.TrimSpace(strings.ReplaceAll(string(b), "\r", ""))
	}
	return s, nil
}

// readSizes reads the sizes of the algorithm in bench-sizes.txt.
func (s *session) readSizes() error {
	sizes, err := suite.ReadSizes(s.sizesFile, s.algo.Name)
	if err != nil {
		return exitf(2, "%v", err)
	}
	s.sizes = sizes
	return nil
}

func exists(path string) bool {
	_, err := os.Stat(path)
	return err == nil
}

// rel is a path relative to the root.
func (c *config) rel(path string) string { return strings.TrimPrefix(path, c.root+"/") }

// runs lists the selected programs of a table (all, multi, single, opt, eco-multi or eco-single;
// empty: every one).
func (s *session) runs(table string) ([]suite.Run, error) {
	all, err := s.algo.Runs(s.sel)
	if err != nil || table == "" {
		return all, err
	}
	var out []suite.Run
	for _, r := range all {
		if s.sizes.In(table, r.Label) {
			out = append(out, r)
		}
	}
	return out, nil
}

// tableRuns are the programs a table measures: its own (runs), and for the opt table its witnesses.
func (s *session) tableRuns(table string) ([]suite.Run, error) {
	runs, err := s.runs(table)
	if err != nil || table != "opt" || s.duelOnly {
		return runs, err
	}
	w, err := s.witnesses(runs)
	return append(runs, w...), err
}

// witnesses are, for the programs opt of a table, every langage pur single and multi program of
// their languages (SPEC §5.4, "Jamais plus lent"): an opt program must beat the fastest of them by 3 %
// at least, measured together, in the same rounds and on the opt size. They are measured whatever
// FILTER keeps, published with the table and never ranked in it: in the results of opt, a
// witness is a label without the suffix -opt.
func (s *session) witnesses(opt []suite.Run) ([]suite.Run, error) {
	langs := map[string]bool{}
	for _, r := range opt {
		langs[suite.LangOf(r.Label)] = true
	}
	all, err := s.algo.Runs(suite.Selection{})
	if err != nil {
		return nil, err
	}
	var out []suite.Run
	for _, r := range all {
		if langs[suite.LangOf(r.Label)] && (s.sizes.In("multi", r.Label) || s.sizes.In("single", r.Label) || s.sizes.In("all", r.Label)) {
			out = append(out, r)
		}
	}
	return out, nil
}

// isWitness says whether label is a witness of the opt table (see witnesses).
func isWitness(table, label string) bool {
	return table == "opt" && !strings.HasSuffix(label, "-opt")
}

// workload is what the programs get for one size: arguments, standard input, and its name in the
// results and in ALGO/expected-sha256.txt.
type workload struct {
	args, input, desc string
}

// workload returns the workload of a size: its arguments (| separates them), or for an algorithm
// that reads input.txt the output of fasta SIZE as standard input.
func (s *session) workload(size string) (workload, error) {
	if size == "none" {
		size = ""
	}
	if s.input != "" {
		input, err := s.fastaInput(size)
		return workload{input: input, desc: "stdin: fasta " + size}, err
	}
	desc := size
	if desc == "" {
		desc = "none"
	}
	return workload{args: strings.ReplaceAll(size, "|", " "), input: os.DevNull, desc: "args: " + desc}, nil
}

// fastaInput writes (once) the output of fasta N into ALGO/bin/input-N.txt, with a built fasta
// program.
func (s *session) fastaInput(n string) (string, error) {
	file := filepath.Join(s.algo.Bin, "input-"+n+".txt")
	if fi, err := os.Stat(file); err == nil && fi.Size() > 0 {
		return file, nil
	}
	bin := filepath.Join(s.root, "algos", "fasta", "bin")
	// The single programs first; those of eco-single when there is no single table.
	var candidates []string
	for _, l := range []string{"c-single", "rust-single", "c-eco-single", "rust-eco-single"} {
		candidates = append(candidates, filepath.Join(bin, l+".run"))
	}
	others, _ := filepath.Glob(filepath.Join(bin, "*.run"))
	var gen []string
	for _, f := range append(candidates, others...) {
		if b, err := os.ReadFile(f); err == nil {
			gen = strings.Fields(string(b))
			break
		}
	}
	if len(gen) == 0 {
		return "", exitf(2, "fasta is not built: make build ALGO=fasta")
	}
	ui.Log("%sgenerating %s (fasta %s)%s", ui.Dim, s.rel(file), n, ui.Reset)
	out, err := os.Create(file + ".tmp")
	if err != nil {
		return "", err
	}
	_, code := proc.Run(append(gen, n), os.DevNull, out, 0)
	out.Close()
	if code != 0 {
		os.Remove(file + ".tmp")
		return "", exitf(2, "fasta %s: exit code %d", n, code)
	}
	return file, os.Rename(file+".tmp", file)
}

// timed runs a program once on a workload, pinned and limited to limit, with its output written to
// out (nil: discarded). It returns its wall time in ms and its exit status (proc.TimedOut: it
// exceeded limit).
func (s *session) timed(r suite.Run, w workload, out io.Writer, limit time.Duration) (int64, int) {
	elapsed, code := proc.Run(append(append([]string{}, s.prefix...), r.Argv(w.args)...), w.input, out, limit)
	return elapsed.Milliseconds(), code
}

// MAX_TIME of a table (SPEC §9.1), unless MAX_TIME is given: refFactor times the trial time of the
// reference program, run first; noRefLimit for a table without reference, or whose reference fails
// or exceeds it (it is also the limit of the reference's own trial).
const (
	refFactor  = 30
	noRefLimit = 60 * time.Second
)

// startupAlgo is the program that does nothing of each language (SPEC §9.3): its time, published as
// a landmark under each table, is not ranked; Java takes about 30 times the start-up of Rust, so
// its MAX_TIME is noRefLimit, not refFactor times the reference.
const startupAlgo = "startup"

// referenceLabel is the label of the reference program of a table: Rust's (SPEC §2).
func referenceLabel(table string) string {
	switch table {
	case "multi":
		return "rust"
	case "eco-multi":
		return "rust-eco"
	}
	return "rust-" + table // rust-single, rust-opt, rust-eco-single
}

// maxTimeRule is MAX_TIME as given, or the rule of §9.1 when it is not: what a table's results
// depend on, before its trial.
func (s *session) maxTimeRule() string {
	if s.maxTime != "" {
		return s.maxTime
	}
	if s.algo.Name == startupAlgo {
		return seconds(noRefLimit)
	}
	return strconv.Itoa(refFactor) + "x-reference"
}

// givenLimit is MAX_TIME as given, else noRefLimit: the limit of a run that sets no MAX_TIME of its
// own (the reference's trial, calibrate).
func (s *session) givenLimit() time.Duration {
	if s.maxTime != "" {
		return s.timeout
	}
	return noRefLimit
}

// seconds writes a limit in seconds, to the tenth.
func seconds(d time.Duration) string {
	return strconv.FormatFloat(d.Seconds(), 'f', 1, 64)
}

// expectedFile holds the SHA-256 of the standard output of an algorithm at each benchmark size, one
// line "SIZE_DESC<tab>sha256". A missing size is recorded the first time most programs agree on an
// output; from then on every program of that size must print exactly it.
const expectedFile = "expected-sha256.txt"

const expectedHeader = `# SHA-256 of the standard output at each benchmark size (make verify, make bench): recorded
# the first time most programs of a size agree on an output; every program must then print it.
`

// reference returns the recorded output of a size, or "".
func (s *session) reference(desc string) string {
	b, _ := os.ReadFile(filepath.Join(s.algo.Dir, expectedFile))
	for l := range strings.Lines(string(b)) {
		if k, v, ok := strings.Cut(strings.TrimRight(l, "\r\n"), "\t"); ok && k == desc {
			v, _, _ = strings.Cut(v, "\t")
			return v
		}
	}
	return ""
}

func sha256File(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

// trial is one run of each program of a table.
type trial struct {
	measured []suite.Run // to measure: the output is the reference (or there is none)
	slow     []string    // slower than MAX_TIME
	failed   []string    // "LABEL<tab>reason": an error, or another output than the reference
	hash     string      // the reference output; empty: none
	maxTime  string      // MAX_TIME of the table, in seconds
}

// trials runs each program of a table once on a workload, in the directory tmp. Without a
// reference output (BENCH_EXPECTED, or ALGO/expected-sha256.txt), it records the one most programs
// agree on (at least two, no tie); when they do not agree, every program that ran is measured.
func (s *session) trials(table string, w workload, tmp string) (*trial, error) {
	t := &trial{}
	ref := s.reference(w.desc)
	if s.expected != "" {
		h, err := sha256File(s.expected)
		if err != nil {
			return nil, exitf(2, "missing output oracle: %s", s.expected)
		}
		ref = h
	}
	runs, err := s.tableRuns(table)
	if err != nil {
		return nil, err
	}
	// The reference first: its trial time sets MAX_TIME for the others.
	ref0 := referenceLabel(table)
	if i := slices.IndexFunc(runs, func(r suite.Run) bool { return r.Label == ref0 }); i > 0 {
		runs = append(append([]suite.Run{runs[i]}, runs[:i]...), runs[i+1:]...)
	}
	limit := s.givenLimit()
	var ran []suite.Run
	hashOf, count, msOf := map[string]string{}, map[string]int{}, map[string]int64{}
	outFile := filepath.Join(tmp, "trial.out")
	defer os.Remove(outFile)
	for _, r := range runs {
		out, err := os.Create(outFile)
		if err != nil {
			return nil, err
		}
		ms, code := s.timed(r, w, out, limit)
		out.Close()
		msOf[r.Label] = ms
		if s.maxTime == "" && r.Label == ref0 && code == 0 && s.algo.Name != startupAlgo {
			limit = refFactor * time.Duration(ms) * time.Millisecond
		}
		switch {
		case code == proc.TimedOut:
			t.slow = append(t.slow, r.Label)
		case code != 0:
			t.failed = append(t.failed, fmt.Sprintf("%s\texit code %d", r.Label, code))
		default:
			h, err := sha256File(outFile)
			if err != nil {
				return nil, err
			}
			hashOf[r.Label] = h
			count[h]++
			ran = append(ran, r)
		}
	}
	t.maxTime = seconds(limit)
	if len(ran) == 0 {
		return t, nil
	}
	if ref == "" {
		n, tie := 0, false
		for h, k := range count {
			if k > n {
				ref, n, tie = h, k, false
			} else if k == n {
				tie = true
			}
		}
		if n < 2 || tie {
			ui.Log("%sno reference output for %s: the programs do not agree (%d outputs); add it to %s by hand%s",
				ui.Yellow, w.desc, len(count), s.rel(filepath.Join(s.algo.Dir, expectedFile)), ui.Reset)
			t.measured = ran
			return t, nil
		}
		if err := s.record(w.desc, ref); err != nil {
			return nil, err
		}
		ui.Log("%sreference output recorded for %s (%d programs agree): %s%s", ui.Dim, w.desc, n,
			s.rel(filepath.Join(s.algo.Dir, expectedFile)), ui.Reset)
	}
	for _, r := range ran {
		if hashOf[r.Label] == ref {
			t.measured = append(t.measured, r)
		} else {
			t.failed = append(t.failed, r.Label+"\toutput differs from the reference")
		}
	}
	t.hash = ref
	s.halfCheck(t, w, msOf, limit)
	return t, nil
}

// halfWork is the reason of a program left out by halfCheck, which the report translates.
const halfWork = "n/2 takes more than 3/4 of the time of n"

// halfCheck runs the admitted programs of threadring and virtualthreads again at n/2 and leaves
// out those whose time there exceeds three quarters of their trial time at n (SPEC §9.1): their
// output can be computed without doing the work, which takes about half the time at n/2.
func (s *session) halfCheck(t *trial, w workload, msOf map[string]int64, limit time.Duration) {
	if s.algo.Name != "threadring" && s.algo.Name != "virtualthreads" {
		return
	}
	n, err := strconv.Atoi(strings.TrimSpace(w.args))
	if err != nil || n < 2 {
		return
	}
	half := workload{args: strconv.Itoa(n / 2), input: w.input, desc: w.desc}
	var kept []suite.Run
	for _, r := range t.measured {
		ms, code := s.timed(r, half, nil, limit)
		if code == 0 && 4*ms > 3*msOf[r.Label] {
			t.failed = append(t.failed, r.Label+"\t"+halfWork)
			continue
		}
		kept = append(kept, r)
	}
	t.measured = kept
}

// record adds the reference output of a size to ALGO/expected-sha256.txt.
func (s *session) record(desc, hash string) error {
	file := filepath.Join(s.algo.Dir, expectedFile)
	text := ""
	if !exists(file) {
		text = expectedHeader
	}
	f, err := os.OpenFile(file, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
	if err != nil {
		return err
	}
	_, err = fmt.Fprintf(f, "%s%s\t%s\n", text, desc, hash)
	if cerr := f.Close(); err == nil {
		err = cerr
	}
	return err
}

// tables are the tables of the algorithm, with their sizes, that TABLE keeps (multi keeps "all").
func (s *session) tables() [][2]string {
	var out [][2]string
	for _, t := range s.sizes.Tables() {
		if s.table == "" || s.table == t[0] || s.table == "multi" && t[0] == "all" {
			out = append(out, t)
		}
	}
	return out
}
