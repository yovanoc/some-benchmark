package page

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"
	"time"
)

// Program is one measured program of a row.
type Program struct {
	Name     string  `json:"name"`
	Lang     string  `json:"lang"`
	Wall     float64 `json:"wall"`
	CPU      float64 `json:"cpu"`
	Mem      float64 `json:"mem"` // MiB
	Runs     int     `json:"runs"`
	Failed   int     `json:"failed"`
	Build    string  `json:"-"` // summarized per language in langInfo; not shown per program
	Run      string  `json:"run"`
	Note     string  `json:"note,omitempty"`
	Excluded string  `json:"excluded,omitempty"`
	Foreign  *Shares `json:"foreign,omitempty"`
	Src      string  `json:"src,omitempty"`
	SrcDir   bool    `json:"srcDir,omitempty"`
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
	Status string `json:"status,omitempty"`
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
	// Toolchains is the content of results-*.toolchains, gathered into Data.Toolchains.
	Toolchains string `json:"-"`
}

// hyperfine is the part of a hyperfine JSON export the report reads.
type hyperfine struct {
	Results []struct {
		Name    string `json:"name"`
		Summary struct {
			Wall struct{ Median float64 } `json:"time_wall_clock"`
			CPU  struct{ Median float64 } `json:"time_cpu"`
			Mem  struct{ Median float64 } `json:"memory_peak_resident"`
		} `json:"summary"`
		Measurements []struct {
			ExitCode int `json:"exit_code"`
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

// tableRows reads the last results of a table (multi, single or opt) of every algorithm, and the
// time of the most recent one.
func tableRows(root, table, suffix string) ([]*Row, time.Time, error) {
	rows := []*Row{}
	var newest time.Time
	algos := filepath.Join(root, "algos")
	// bench/ names every table with the CPU budget: results-{multi,single,opt}-cpuN, results-cpuN.
	names := map[string][]string{"single": {"results-single"}, "opt": {"results-opt"}}[table]
	if names == nil {
		names = []string{"results-multi", "results"}
	}
	for _, algo := range algorithms(algos) {
		bins := filepath.Join(algos, algo, "bin")
		for _, name := range names {
			base := filepath.Join(bins, name+suffix)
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
				for _, m := range r.Measurements {
					if m.ExitCode != 0 {
						failed++
					}
				}
				row.Programs = append(row.Programs, &Program{Name: r.Name, Lang: langOf(r.Name),
					Wall: r.Summary.Wall.Median, CPU: r.Summary.CPU.Median, Mem: r.Summary.Mem.Median / (1 << 20),
					Runs: len(r.Measurements), Failed: failed,
					Build: read(filepath.Join(bins, r.Name+".cmd")),
					Run:   strings.ReplaceAll(read(filepath.Join(bins, r.Name+".run")), root+"/", "")})
			}
			row.StdoutSha256 = read(base + ".stdout-sha256")
			if row.StdoutSha256 != "" && !sha256Hex.MatchString(row.StdoutSha256) {
				return nil, newest, fmt.Errorf("%s: invalid stdout SHA-256", base)
			}
			// The Go harness writes .failed even when empty; older .slow files mixed failures and timeouts.
			_, failedFileErr := os.Stat(base + ".failed")
			for n := range strings.FieldsSeq(read(base + ".slow")) {
				status := ""
				if failedFileErr == nil {
					status = "timeout"
				}
				row.Slow = append(row.Slow, &Unmeasured{Name: n, Lang: langOf(n), Status: status})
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
			for _, p := range row.Slow {
				if status, ok := row.Env.Get("PREFLIGHT." + p.Name); ok {
					p.Status = status
				}
			}
			rows = append(rows, row)
			break
		}
	}
	return rows, newest, nil
}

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
