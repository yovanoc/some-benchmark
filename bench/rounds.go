package main

import (
	"encoding/json"
	"fmt"
	"math"
	"math/rand/v2"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"

	"somebenchmark/bench/internal/proc"
	"somebenchmark/bench/internal/suite"
	"somebenchmark/bench/internal/ui"
)

// The measurement of a table (SPEC §9.1, point 2 and 3): a warmup round that is not counted, then
// rounds rounds; a round runs each admitted program once, in an order drawn at random for that
// round. Each run is a new process, its standard input redirected from the input file and its
// output written to a file in memory (tmpfs), whose SHA-256 is checked after the run, out of the
// measured time: a single wrong output, failure or run over MAX_TIME leaves the program out of the
// table. The size of the environment changes at each run (BENCH_PAD, 0 to maxPad bytes) and address
// space randomization stays on, so that the layout of the stack and code is noise, not a bias.

// maxPad is the largest padding of the environment, in bytes.
const maxPad = 4096

// minRounds is the number of rounds of SPEC §9.1 (at least 10, 6 for the moment: the fewest with a
// 95 % interval of the median, 96.9 % from the fastest to the slowest); BENCH_RUNS may ask for more.
const minRounds = 6

// measurement is the result of the rounds of a table: the runs of each program left in it, round
// by round (every program has one run per round), and the programs it left out.
type measurement struct {
	Seed     uint64
	Rounds   int
	Warmup   int
	Start    time.Time
	Out      string // directory of the outputs
	Results  []*programRuns
	Table    string       // the table measured
	OptCheck []optVerdict // of the opt table: the rule "Jamais plus lent" (optCheck)
	slow     []string
	failed   []string
}

type programRuns struct {
	run  suite.Run
	cmd  string
	runs []runSample
}

type runSample struct {
	proc.Sample
	Round, Order, Pad int
}

// rounds measures the programs t admitted, on the workload w.
func (s *session) rounds(w workload, t *trial, tmp string) (*measurement, error) {
	m := &measurement{Seed: s.seed, Rounds: s.nRounds, Warmup: 1, Start: time.Now().UTC()}
	if s.smoke {
		m.Warmup = 0
	}
	if m.Seed == 0 {
		m.Seed = rand.Uint64()
	}
	rng := rand.New(rand.NewPCG(m.Seed, 0x9e3779b97f4a7c15))
	dir, err := memDir(tmp)
	if err != nil {
		return nil, err
	}
	defer os.RemoveAll(dir)
	m.Out = dir
	// Every run goes through the launcher, so that its peak resident set is the program's alone.
	launcher, err := proc.Launcher(filepath.Join(s.root, "bench", "bin"))
	if err != nil {
		return nil, exitf(2, "%v", err)
	}
	limit, err := time.ParseDuration(t.maxTime + "s")
	if err != nil {
		return nil, err
	}
	live := map[string]*programRuns{}
	for _, r := range t.measured {
		p := &programRuns{run: r, cmd: strings.TrimSpace(r.Command + " " + w.args)}
		m.Results = append(m.Results, p)
		live[r.Label] = p
	}
	base := os.Environ()
	outFile := filepath.Join(dir, "out")
	total := m.Warmup + m.Rounds
	for round := -m.Warmup; round < m.Rounds; round++ {
		order := slices.Clone(m.Results)
		rng.Shuffle(len(order), func(i, j int) { order[i], order[j] = order[j], order[i] })
		ui.Log("%sround %d/%d%s%s", ui.Dim, round+m.Warmup+1, total, map[bool]string{true: " (warmup)"}[round < 0], ui.Reset)
		for pos, p := range order {
			if live[p.run.Label] == nil {
				continue
			}
			pad := rng.IntN(maxPad + 1)
			env := append(slices.Clone(base), "BENCH_PAD="+strings.Repeat("x", pad))
			out, err := os.Create(outFile)
			if err != nil {
				return nil, err
			}
			sample := proc.Measure(append(append([]string{}, s.prefix...), p.run.Argv(w.args)...), w.input, out, limit, env, launcher)
			out.Close()
			reason := ""
			switch {
			case sample.Code == proc.TimedOut:
				m.slow = append(m.slow, p.run.Label)
				ui.Log("%sleft out (slower than %ss in round %d): %s%s", ui.Yellow, t.maxTime, round+1, p.run.Label, ui.Reset)
			case sample.Code != 0:
				reason = fmt.Sprintf("exit code %d", sample.Code)
			case t.hash != "":
				h, err := sha256File(outFile)
				if err != nil {
					return nil, err
				}
				if h != t.hash {
					reason = "output differs from the reference"
				}
			}
			if reason != "" {
				m.failed = append(m.failed, p.run.Label+"\t"+reason)
				ui.Log("%sleft out (failed in round %d): %s: %s%s", ui.Red, round+1, p.run.Label, reason, ui.Reset)
			}
			if sample.Code != 0 || reason != "" {
				delete(live, p.run.Label)
				continue
			}
			if round >= 0 {
				p.runs = append(p.runs, runSample{Sample: sample, Round: round, Order: pos, Pad: pad})
			}
		}
	}
	m.Results = slices.DeleteFunc(m.Results, func(p *programRuns) bool { return live[p.run.Label] == nil })
	return m, nil
}

// memDir is a new directory for the outputs of the programs in memory: in /dev/shm, else in the
// temporary directory of the system when it is a tmpfs, else in dir (with a warning).
func memDir(dir string) (string, error) {
	for _, d := range []string{"/dev/shm", os.TempDir()} {
		var st syscall.Statfs_t
		if syscall.Statfs(d, &st) == nil && st.Type == 0x01021994 { // TMPFS_MAGIC
			if out, err := os.MkdirTemp(d, "bench-out."); err == nil {
				return out, nil
			}
		}
	}
	ui.Log("%sno tmpfs found: the outputs go to %s%s", ui.Yellow, dir, ui.Reset)
	return os.MkdirTemp(dir, "out.")
}

// median of values (sorted in place).
func median(v []float64) float64 {
	slices.Sort(v)
	n := len(v)
	if n == 0 {
		return math.NaN()
	}
	if n%2 == 1 {
		return v[n/2]
	}
	return (v[n/2-1] + v[n/2]) / 2
}

// medianCI is the 95 % confidence interval of the median of n runs, as the ranks (1-based) of the
// sorted runs that bound it: the largest j with P(Bin(n, 1/2) < j) <= 2.5 %, and n+1-j (Hoefler
// and Belli, SC15). With fewer than 6 runs there is none: 0, 0.
func medianCI(n int) (int, int) {
	cum, p := 0.0, math.Pow(0.5, float64(n))
	j := 0
	for k := 0; k <= n; k++ {
		if k > 0 {
			p *= float64(n-k+1) / float64(k)
		}
		if cum+p > 0.025 {
			break
		}
		cum += p
		j = k + 1
	}
	if j < 1 {
		return 0, 0
	}
	return j, n + 1 - j
}

// jsonValue is a value with its unit, as hyperfine exports it.
type jsonValue struct {
	Value float64 `json:"value"`
	Unit  string  `json:"unit"`
}

type jsonMedian struct {
	Median float64 `json:"median"`
	Low    float64 `json:"ci95_low,omitempty"`
	High   float64 `json:"ci95_high,omitempty"`
}

// writeJSON writes the measurement in the shape of a hyperfine export (schema 2, which the report
// reads), with the round, the place in the round and the padding of each run, and the seed.
func (m *measurement) writeJSON(path string) error {
	type meas struct {
		Round  int       `json:"round"`
		Order  int       `json:"order"`
		Pad    int       `json:"env_pad"`
		Wall   jsonValue `json:"time_wall_clock"`
		CPU    jsonValue `json:"time_cpu"`
		User   jsonValue `json:"time_user"`
		Sys    jsonValue `json:"time_system"`
		Mem    jsonValue `json:"memory_peak_resident"`
		Status int       `json:"exit_code"`
	}
	type result struct {
		Command string `json:"command"`
		Name    string `json:"name"`
		Summary struct {
			Wall jsonMedian `json:"time_wall_clock"`
			CPU  jsonMedian `json:"time_cpu"`
			Mem  jsonMedian `json:"memory_peak_resident"`
		} `json:"summary"`
		Measurements []meas `json:"measurements"`
	}
	doc := struct {
		Schema   int `json:"schema_version"`
		Metadata struct {
			Tool      string       `json:"tool"`
			Rules     int          `json:"rules"`
			Seed      uint64       `json:"seed"`
			Rounds    int          `json:"rounds"`
			Warmup    int          `json:"warmup"`
			MaxPad    int          `json:"env_pad_max"`
			Start     string       `json:"start_time"`
			Witnesses []string     `json:"witnesses,omitempty"`
			OptCheck  []optVerdict `json:"opt_check,omitempty"`
		} `json:"metadata"`
		Primary string   `json:"primary_metric"`
		Results []result `json:"results"`
	}{Schema: 2, Primary: "time_wall_clock", Results: []result{}}
	doc.Metadata.Tool, doc.Metadata.Rules, doc.Metadata.Seed = "bench", measureRules, m.Seed
	doc.Metadata.Rounds, doc.Metadata.Warmup, doc.Metadata.MaxPad = m.Rounds, m.Warmup, maxPad
	doc.Metadata.Start = m.Start.Format(time.RFC3339)
	doc.Metadata.OptCheck = m.OptCheck
	for _, p := range m.Results {
		if isWitness(m.Table, p.run.Label) {
			doc.Metadata.Witnesses = append(doc.Metadata.Witnesses, p.run.Label)
		}
	}
	for _, p := range m.Results {
		r := result{Command: p.cmd, Name: p.run.Label}
		var wall, cpu, mem []float64
		for _, s := range p.runs {
			x := meas{Round: s.Round, Order: s.Order, Pad: s.Pad, Status: s.Code,
				Wall: jsonValue{s.Wall.Seconds(), "second"}, CPU: jsonValue{(s.User + s.Sys).Seconds(), "second"},
				User: jsonValue{s.User.Seconds(), "second"}, Sys: jsonValue{s.Sys.Seconds(), "second"},
				Mem: jsonValue{float64(s.MaxRSS), "byte"}}
			r.Measurements = append(r.Measurements, x)
			wall, cpu, mem = append(wall, x.Wall.Value), append(cpu, x.CPU.Value), append(mem, x.Mem.Value)
		}
		r.Summary.Wall, r.Summary.CPU, r.Summary.Mem = summary(wall), summary(cpu), summary(mem)
		doc.Results = append(doc.Results, r)
	}
	b, err := json.MarshalIndent(doc, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(b, '\n'), 0o644)
}

// summary is the median of values and its 95 % confidence interval (none under 6 values).
func summary(v []float64) jsonMedian {
	s := slices.Clone(v)
	out := jsonMedian{Median: median(s)}
	if lo, hi := medianCI(len(s)); lo > 0 {
		out.Low, out.High = s[lo-1], s[hi-1]
	}
	return out
}

// markdown is the table of the measurement: one line per program, by median wall time.
func (m *measurement) markdown() string {
	var b strings.Builder
	fmt.Fprintf(&b, "%d manches (+%d d'échauffement), ordre tiré au hasard à chaque manche (graine %d).\n\n", m.Rounds, m.Warmup, m.Seed)
	b.WriteString("| Programme | Temps réel, médiane (s) | IC 95 % (s) | Min (s) | Max (s) | Temps CPU, médiane (s) | Mémoire, médiane (Mio) |\n|:---|---:|---:|---:|---:|---:|---:|\n")
	type line struct {
		name           string
		wall, cpu, mem jsonMedian
		lo, hi         float64
	}
	var lines []line
	for _, p := range m.Results {
		var wall, cpu, mem []float64
		for _, s := range p.runs {
			wall, cpu, mem = append(wall, s.Wall.Seconds()), append(cpu, (s.User+s.Sys).Seconds()), append(mem, float64(s.MaxRSS)/(1<<20))
		}
		name := "`" + p.run.Label + "`"
		if isWitness(m.Table, p.run.Label) {
			name += " (témoin, non classé)"
		}
		l := line{name: name, wall: summary(wall), cpu: summary(cpu), mem: summary(mem)}
		if len(wall) > 0 {
			l.lo, l.hi = slices.Min(wall), slices.Max(wall)
		}
		lines = append(lines, l)
	}
	slices.SortFunc(lines, func(a, b line) int { return cmpFloat(a.wall.Median, b.wall.Median) })
	for _, l := range lines {
		ci := "–"
		if l.wall.High > 0 {
			ci = fmt.Sprintf("%.3f – %.3f", l.wall.Low, l.wall.High)
		}
		fmt.Fprintf(&b, "| %s | %.3f | %s | %.3f | %.3f | %.3f | %.1f |\n", l.name, l.wall.Median, ci, l.lo, l.hi, l.cpu.Median, l.mem.Median)
	}
	return b.String()
}

func cmpFloat(a, b float64) int {
	switch {
	case a < b:
		return -1
	case a > b:
		return 1
	}
	return 0
}
