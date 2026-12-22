package page

import (
	"encoding/json"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strconv"
	"strings"
	"time"
)

// Program is one measured program of a row.
type Program struct {
	Name string  `json:"name"`
	Lang string  `json:"lang"`
	Wall float64 `json:"wall"`
	CPU  float64 `json:"cpu"`
	Mem  float64 `json:"mem"` // MiB
	Runs int     `json:"runs"`
	// W, C and M are the wall time (s), CPU time (s) and peak RSS (MiB) of each run, in the order of
	// the rounds (SPEC §9.1): the page computes from them the confidence intervals of §10.
	W        []float64 `json:"w,omitempty"`
	C        []float64 `json:"c,omitempty"`
	M        []float64 `json:"m,omitempty"`
	Failed   int       `json:"failed"`
	Build    string    `json:"-"` // summarized per language in langInfo; not shown per program
	Run      string    `json:"run"`
	Note     string    `json:"note,omitempty"`
	Excluded string    `json:"excluded,omitempty"`
	// Opt is, for an opt program, the check of SPEC §5.4 (optText); a program that fails it is Excluded.
	Opt     string  `json:"opt,omitempty"`
	Foreign *Shares `json:"foreign,omitempty"`
	Src     string  `json:"src,omitempty"`
	SrcDir  bool    `json:"srcDir,omitempty"`
}

// Shares is the share of the CPU time of a program spent in libraries of other languages.
type Shares struct {
	Pct     float64 `json:"pct"`
	Unknown float64 `json:"unknown"`
	Libs    Libs    `json:"libs"`
}

// Unmeasured is a program left out of a row: slower than MAX_TIME, or failed (with the reason).
type Unmeasured struct {
	Name   string `json:"name"`
	Lang   string `json:"lang"`
	Failed string `json:"failed,omitempty"`
	Src    string `json:"src,omitempty"`
	SrcDir bool   `json:"srcDir,omitempty"`
}

// Row is one algorithm of one table.
type Row struct {
	Algo         string          `json:"algo"`
	Size         string          `json:"size"`
	Programs     []*Program      `json:"programs"`
	Env          Ordered[string] `json:"env"`
	Model        string          `json:"model"`
	StdoutSha256 string          `json:"stdoutSha256"`
	Slow         []*Unmeasured   `json:"slow"`
	// Machine is the description of the machine (results-*.machine, SPEC §9.2).
	Machine Ordered[string] `json:"machine"`
	// Seed, Rounds and Warmup describe the rounds of the measurement (bench/rounds.go); none for
	// results measured before them, with hyperfine.
	Seed   uint64 `json:"seed,omitempty"`
	Rounds int    `json:"rounds,omitempty"`
	Warmup int    `json:"warmup,omitempty"`
	// Witnesses are, in the opt table, the single and multi programs measured with the opt programs
	// (SPEC §5.4, "Jamais plus lent"): shown in the details of the row, never ranked; OptCheck is the
	// check of each opt program against the fastest of its language (bench/optcheck.go).
	Witnesses []*Program   `json:"witnesses,omitempty"`
	OptCheck  []OptVerdict `json:"optCheck,omitempty"`
	// Toolchains is the content of results-*.toolchains, gathered into Data.Toolchains.
	Toolchains string `json:"-"`
}

// OptVerdict is the check of an opt program (SPEC §5.4), as bench writes it: Status is faster,
// copy, not-faster or no-witness.
type OptVerdict struct {
	Program string  `json:"program"`
	Witness string  `json:"witness,omitempty"`
	Ratio   float64 `json:"ratio,omitempty"`
	Low     float64 `json:"ci95_low,omitempty"`
	High    float64 `json:"ci95_high,omitempty"`
	Status  string  `json:"status"`
	Reason  string  `json:"reason,omitempty"`
}

// hyperfine is the part of a hyperfine JSON export the report reads.
type hyperfine struct {
	Metadata struct {
		Seed     uint64       `json:"seed"`
		Rounds   int          `json:"rounds"`
		Warmup   int          `json:"warmup"`
		OptCheck []OptVerdict `json:"opt_check"`
	} `json:"metadata"`
	Results []struct {
		Name    string `json:"name"`
		Summary struct {
			Wall struct{ Median float64 } `json:"time_wall_clock"`
			CPU  struct{ Median float64 } `json:"time_cpu"`
			Mem  struct{ Median float64 } `json:"memory_peak_resident"`
		} `json:"summary"`
		Measurements []struct {
			ExitCode int                     `json:"exit_code"`
			Wall     struct{ Value float64 } `json:"time_wall_clock"`
			CPU      struct{ Value float64 } `json:"time_cpu"`
			Mem      struct{ Value float64 } `json:"memory_peak_resident"`
		} `json:"measurements"`
	} `json:"results"`
}

// read returns the content of a file without surrounding white space, or "".
func read(path string) string {
	b, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(b))
}

func langOf(label string) string {
	lang, _, _ := strings.Cut(label, "-")
	return lang
}

var sha256Hex = regexp.MustCompile(`^[0-9a-f]{64}$`)

// algorithms returns the algorithms in Order, then the other directories of algos by name.
func algorithms(algos string) []string {
	out := slices.Clone(Order)
	entries, _ := os.ReadDir(algos)
	var extra []string
	for _, e := range entries {
		if e.IsDir() && !slices.Contains(Order, e.Name()) {
			extra = append(extra, e.Name())
		}
	}
	sort.Strings(extra)
	return append(out, extra...)
}

// tableRows reads the last results of a table (multi, single, opt, eco-multi or eco-single) of every
// algorithm, in results/ALGO (the builds, .cmd and .run, stay in ALGO/bin), and the
// time of the most recent one.
func tableRows(root, table, suffix string) ([]*Row, time.Time, error) {
	rows := []*Row{}
	var newest time.Time
	algos := filepath.Join(root, "algos")
	// bench/ names every table with the CPU budget: results-{multi,single,opt,eco-multi,eco-single}-cpuN,
	// results-cpuN ("all", shown as multi).
	names := []string{"results-" + table}
	if table == "multi" {
		names = []string{"results-multi", "results"}
	}
	for _, algo := range algorithms(algos) {
		// Results left from a table since removed (its directory is gone) are not shown.
		if fi, err := os.Stat(filepath.Join(algos, algo, table)); err != nil || !fi.IsDir() {
			continue
		}
		bins := filepath.Join(algos, algo, "bin")
		for _, name := range names {
			base := filepath.Join(root, "results", algo, name+suffix)
			raw, err := os.ReadFile(base + ".json")
			if err != nil {
				continue
			}
			var h hyperfine
			if json.Unmarshal(raw, &h) != nil {
				continue // being written by a bench in progress
			}
			if fi, err := os.Stat(base + ".json"); err == nil && fi.ModTime().After(newest) {
				newest = fi.ModTime()
			}
			row := &Row{Algo: algo, Size: read(base + ".size"), Programs: []*Program{}, Model: read(base + ".model"),
				Slow: []*Unmeasured{}, Toolchains: read(base + ".toolchains")}
			for _, r := range h.Results {
				failed := 0
				var w, c, mem []float64
				for _, m := range r.Measurements {
					if m.ExitCode != 0 {
						failed++
					}
					w = append(w, round(m.Wall.Value, 1e5))
					c = append(c, round(m.CPU.Value, 1e5))
					mem = append(mem, round(m.Mem.Value/(1<<20), 100))
				}
				row.Programs = append(row.Programs, &Program{Name: r.Name, Lang: langOf(r.Name),
					Wall: r.Summary.Wall.Median, CPU: r.Summary.CPU.Median, Mem: r.Summary.Mem.Median / (1 << 20),
					Runs: len(r.Measurements), Failed: failed, W: w, C: c, M: mem,
					Build: read(filepath.Join(bins, r.Name+".cmd")),
					Run:   strings.ReplaceAll(read(filepath.Join(bins, r.Name+".run")), root+"/", "")})
			}
			row.Seed, row.Rounds, row.Warmup = h.Metadata.Seed, h.Metadata.Rounds, h.Metadata.Warmup
			if table == "opt" {
				// The witnesses (labels without -opt) leave the programs of the row, and those that failed
				// leave its unmeasured ones: an opt program is never ranked against them.
				row.OptCheck = h.Metadata.OptCheck
				for _, p := range row.Programs {
					if !strings.HasSuffix(p.Name, "-opt") {
						row.Witnesses = append(row.Witnesses, p)
					}
				}
				row.Programs = slices.DeleteFunc(row.Programs, func(p *Program) bool { return !strings.HasSuffix(p.Name, "-opt") })
			}
			for l := range strings.Lines(read(base + ".machine")) {
				if k, v, ok := strings.Cut(strings.TrimRight(l, "\n"), "="); ok {
					row.Machine.Set(k, v)
				}
			}
			row.StdoutSha256 = read(base + ".stdout-sha256")
			if row.StdoutSha256 != "" && !sha256Hex.MatchString(row.StdoutSha256) {
				return nil, newest, fmt.Errorf("%s: invalid stdout SHA-256", base)
			}
			for n := range strings.FieldsSeq(read(base + ".slow")) {
				row.Slow = append(row.Slow, &Unmeasured{Name: n, Lang: langOf(n)})
			}
			// Programs that failed (error or output other than the reference): "label<tab>reason".
			for l := range strings.Lines(read(base + ".failed")) {
				if strings.TrimSpace(l) == "" {
					continue
				}
				label, reason, ok := strings.Cut(strings.TrimRight(l, "\n"), "\t")
				if !ok {
					reason = "échec"
				}
				row.Slow = append(row.Slow, &Unmeasured{Name: label, Lang: langOf(label), Failed: reason})
			}
			for l := range strings.Lines(read(base + ".env")) {
				if k, v, ok := strings.Cut(strings.TrimRight(l, "\n"), "="); ok {
					row.Env.Set(k, v)
				}
			}
			if table == "opt" {
				row.Slow = slices.DeleteFunc(row.Slow, func(u *Unmeasured) bool { return !strings.HasSuffix(u.Name, "-opt") })
			}
			rows = append(rows, row)
			break
		}
	}
	return rows, newest, nil
}

// round rounds x to 1/scale, so that the runs embedded in the page stay short.
func round(x, scale float64) float64 { return math.Round(x*scale) / scale }

var textLine = regexp.MustCompile(`^\s*([\w-]+)\s+([\w.-]+)\s*:\s*(.+)$`)

// programTexts reads the lines "algo label: text" of a file: {"algo label": text}.
func programTexts(path string) map[string]string {
	out := map[string]string{}
	for l := range strings.Lines(read(path)) {
		l = strings.TrimRight(l, "\n")
		if m := textLine.FindStringSubmatch(l); m != nil && !strings.HasPrefix(strings.TrimLeft(l, " \t"), "#") {
			out[m[1]+" "+m[2]] = strings.TrimSpace(m[3])
		}
	}
	return out
}

// optVerdict is the check of the opt program label in the row, or nil.
func optVerdict(r *Row, label string) *OptVerdict {
	for i := range r.OptCheck {
		if r.OptCheck[i].Program == label {
			return &r.OptCheck[i]
		}
	}
	return nil
}

// optText describes the check of an opt program (SPEC §5.4, "Jamais plus lent") in French.
func optText(v *OptVerdict) string {
	num := func(x float64) string { return strings.Replace(strconv.FormatFloat(x, 'f', 2, 64), ".", ",", 1) }
	vs := ""
	if v.Witness != "" && v.Ratio > 0 {
		vs = fmt.Sprintf("%s × le temps de %s", num(v.Ratio), v.Witness)
		if v.High > 0 {
			vs += fmt.Sprintf(" (IC 95 %% %s – %s)", num(v.Low), num(v.High))
		}
	}
	switch v.Status {
	case "faster":
		return "Conforme (SPEC §5.4) : plus rapide que le meilleur programme single ou multi de son langage, " + vs
	case "copy":
		return "Copie du programme single ou multi, justifiée (SPEC §5.4) : " + v.Reason
	case "not-faster":
		return "Non conforme (SPEC §5.4) : pas plus rapide de 3 % au moins que le meilleur programme single ou multi de son langage, avec un intervalle de confiance entièrement sous 1 : " + vs
	}
	return "Sans témoin (SPEC §5.4) : aucun programme single ou multi de son langage n'a été mesuré avec lui"
}
