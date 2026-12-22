// Package page builds report.html: the last `make bench` results (bin/results*-cpuN.json, .size,
// .slow...) of every algorithm in one self-contained HTML page, one row per benchmark, one column
// per language, each cell the program of that language (in écosystème, the
// geometric mean of its libraries), ranked in its row by template.html (SPEC §10). The data of the
// report.html of every git tag is embedded too, so that the page can show the earlier versions.
package page

import (
	"bytes"
	"encoding/json"
	"errors"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"time"

	"somebenchmark/report/internal/libs"
)

// Version of the report, shown on the page.
const Version = "1.9"

// Langs are the languages, in the order of the columns: key and name.
var Langs = [][2]string{{"tenor", "Tenor"}, {"c", "C"}, {"rust", "Rust"}, {"zig", "Zig"}, {"nim", "Nim"},
	{"go", "Go"}, {"java", "Java"}, {"csharp", "C#"}}

// tableNames are the tables, in the order of the page: langage pur, then écosystème.
var tableNames = []string{"multi", "single", "opt", "eco-multi", "eco-single"}

// Order is the order of the rows of every table (and of the tagged versions): first the algorithms
// of all three langage pur tables, so that a row holds the same algorithm from one tab to the other, then those
// of the single and optimized tables only, then those of the multi-thread table only.
var Order = []string{"fannkuchredux", "mandelbrot", "fasta", "knucleotide", "revcomp", "binarytrees", "regexredux",
	"spectralnorm",
	"nbody", "pidigits", "bignums", "jsonparse", "jsonserialize", "zstd",
	"threadring", "virtualthreads"}

// Tables are the rows of the five tables: multi, single and opt make the "langage pur" category,
// eco-multi and eco-single the "écosystème" one. Each table is ranked and scored on its own.
type Tables struct {
	Multi     []*Row `json:"multi"`
	Single    []*Row `json:"single"`
	Opt       []*Row `json:"opt,omitempty"`
	EcoMulti  []*Row `json:"eco-multi,omitempty"`
	EcoSingle []*Row `json:"eco-single,omitempty"`
}

// Data is the payload of the page (script#data), read by template.html.
type Data struct {
	Version string      `json:"version"`
	CPU     string      `json:"cpu"`
	Model   string      `json:"model"`
	Date    string      `json:"date"`
	MaxTime float64     `json:"maxTime"`
	Langs   [][2]string `json:"langs"`
	// Toolchains are the versions the results were measured with (see toolchains).
	Toolchains []Toolchain          `json:"toolchains"`
	Tables     Tables               `json:"tables"`
	LangInfo   map[string]*LangInfo `json:"langInfo"`
	// LangInfoByTable is LangInfo for the rows of each table.
	LangInfoByTable map[string]map[string]*LangInfo `json:"langInfoByTable,omitempty"`
	Source          *WebSource                      `json:"source"`
	History         []Tagged                        `json:"history"`
	// Startup is, for each table, the row of the programs that do nothing (algos/startup, SPEC §9.3),
	// shown under the table as a landmark and never ranked: the multi row for the tables run on
	// BENCH_CPU cores (multi, opt, eco-multi), the single row for those run on one (single, eco-single).
	Startup map[string]*Row `json:"startup,omitempty"`
	// Spec is SPEC.md rendered to HTML (specHTML), shown by the page at #spec.
	Spec string `json:"spec,omitempty"`
}

// StartupAlgo is the algorithm of the programs that do nothing (SPEC §9.3).
const StartupAlgo = "startup"

// Build gathers the data of the page from root (the directory of algos/), for the CPU budget cpu
// ("" : results without one).
func Build(root, cpu string) (*Data, error) {
	suffix := ""
	if cpu != "" {
		suffix = "-cpu" + cpu
	}
	byTable := map[string][]*Row{}
	startup := map[string]*Row{}
	var all []*Row
	var newest time.Time
	for _, table := range tableNames {
		rows, t, err := tableRows(root, table, suffix)
		if err != nil {
			return nil, err
		}
		// The programs that do nothing are no row of the grid (Startup).
		if i := slices.IndexFunc(rows, func(r *Row) bool { return r.Algo == StartupAlgo }); i >= 0 {
			startup[table] = rows[i]
			rows = slices.Delete(rows, i, i+1)
		}
		byTable[table] = rows
		all = append(all, rows...)
		if t.After(newest) {
			newest = t
		}
	}
	if len(all) == 0 {
		return nil, errors.New("no results" + suffix + ".json found: run make bench first")
	}
	models := map[string]bool{}
	for _, r := range all {
		models[r.Model] = true
	}
	model := "modèles multiples ou non renseignés"
	if len(models) == 1 {
		for m := range models {
			model = m
		}
	}
	if model == "" {
		model = "modèle CPU non renseigné"
	}
	// MAX_TIME of the benches, recorded in .env (results without it were made with the old default, 60 s).
	maxTime := 0.0
	for _, r := range all {
		v, _ := r.Env.Get("MAX_TIME")
		t := 60.0
		if v != "" {
			var err error
			if t, err = strconv.ParseFloat(v, 64); err != nil {
				return nil, err
			}
		}
		maxTime = max(maxTime, t)
	}
	d := &Data{Version: Version, CPU: cpu, Model: model, Date: newest.Local().Format("2006-01-02"),
		MaxTime: maxTime, Langs: Langs, Toolchains: toolchains(all), Tables: Tables{Multi: byTable["multi"], Single: byTable["single"], Opt: byTable["opt"],
			EcoMulti: byTable["eco-multi"], EcoSingle: byTable["eco-single"]}}

	// Notes of the programs that use a library outside their standard library (package libs), the
	// programs report-exclude.txt leaves out of the ranking (shown in the details only, with the
	// reason), and the share of the CPU time spent in libraries of other languages (make foreign).
	algos := filepath.Join(root, "algos")
	excluded := programTexts(filepath.Join(root, "report-exclude.txt"))
	for table, rows := range byTable {
		for _, r := range rows {
			shares := foreignShares(algos, r.Algo)
			for _, p := range r.Programs {
				note, err := libs.Note(libs.ProgramDir(algos, r.Algo, table, p.Name, p.Lang), p.Lang)
				if err != nil {
					return nil, err
				}
				p.Note = note
				p.Excluded = excluded[r.Algo+" "+p.Name]
				if v := optVerdict(r, p.Name); v != nil {
					p.Opt = optText(v)
					if v.Status == "not-faster" && p.Excluded == "" {
						p.Excluded = p.Opt
					}
				}
				if s, ok := shares[p.Name]; ok {
					p.Foreign = &Shares{Pct: s.Foreign, Unknown: s.Unknown, Libs: s.Libs}
				}
			}
		}
	}

	// The build and run summary of each language: over every table (older pages), and per table, so
	// that the tooltip of a column gives the threads and pinning of the table shown.
	infoRows := func(rows []*Row) []infoRow {
		var out []infoRow
		for _, r := range rows {
			ir := infoRow{algo: r.Algo, env: r.Env.Get}
			for _, p := range r.Programs {
				ir.progs = append(ir.progs, infoProgram{p.Lang, p.Build, p.Run})
			}
			out = append(out, ir)
		}
		return out
	}
	d.LangInfo = langInfo(infoRows(all))
	d.LangInfoByTable = map[string]map[string]*LangInfo{}
	for table, rows := range byTable {
		if len(rows) > 0 {
			d.LangInfoByTable[table] = langInfo(infoRows(rows))
		}
	}

	if err := attachSources(root, all); err != nil {
		return nil, err
	}
	// The programs that do nothing link to their code too.
	if err := attachSources(root, slices.Collect(maps.Values(startup))); err != nil {
		return nil, err
	}
	if len(startup) > 0 {
		d.Startup = map[string]*Row{}
		for table, from := range map[string]string{"multi": "multi", "opt": "multi", "eco-multi": "multi", "single": "single", "eco-single": "single"} {
			if r := startup[from]; r != nil {
				d.Startup[table] = r
			}
		}
	}
	spec, err := specHTML(root)
	if err != nil {
		return nil, err
	}
	d.Spec = spec
	d.Source = webSource(root)
	d.History = taggedReports(root)
	return d, nil
}

// attachSources sets src and srcDir on every program of the rows, measured or not (slow, failed).
func attachSources(root string, rows []*Row) error {
	cache := map[string]map[string]Source{}
	for _, r := range rows {
		paths, ok := cache[r.Algo]
		if !ok {
			files, err := algoFiles(root, r.Algo)
			if err != nil {
				return err
			}
			paths = sourcePaths(r.Algo, files, func(p string) string { return read(filepath.Join(root, p)) })
			cache[r.Algo] = paths
		}
		for _, p := range r.Programs {
			if s, ok := lookupSource(paths, p.Name); ok {
				p.Src, p.SrcDir = s.Path, s.Dir
			}
		}
		for _, p := range r.Slow { // programs not measured link to their code too
			if s, ok := lookupSource(paths, p.Name); ok {
				p.Src, p.SrcDir = s.Path, s.Dir
			}
		}
	}
	return nil
}

// algoFiles lists the files of an algorithm (paths relative to root), without its bin/ and the
// target/ of Cargo.
func algoFiles(root, algo string) ([]string, error) {
	var files []string
	dir := filepath.Join(root, "algos", algo)
	err := filepath.WalkDir(dir, func(path string, e fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if e.IsDir() && (e.Name() == "target" || path == filepath.Join(dir, "bin")) {
			return filepath.SkipDir
		}
		if !e.IsDir() {
			rel, _ := filepath.Rel(root, path)
			files = append(files, filepath.ToSlash(rel))
		}
		return nil
	})
	if errors.Is(err, fs.ErrNotExist) {
		return nil, nil
	}
	return files, err
}

// Render writes the page: the template with its data.
func Render(d *Data, template []byte, out string) error {
	payload, err := json.Marshal(d) // escapes < and >: the payload cannot close its script element
	if err != nil {
		return err
	}
	page := bytes.Replace(template, []byte("/*DATA*/null"), payload, 1)
	if bytes.Equal(page, template) {
		return errors.New("template: /*DATA*/null not found")
	}
	return os.WriteFile(out, page, 0o644)
}

// Toolchain is the version of a compiler or runtime (key: a language of Langs, or a tool such as
// hyperfine), with details: build tool, libraries.
type Toolchain struct {
	Key     string `json:"key"`
	Version string `json:"version"`
	Detail  string `json:"detail"`
}

// toolchains returns the versions the results were measured with (bench versions, recorded in each
// results-*.toolchains as "key<tab>version<tab>detail" lines), in the order of the first table,
// every version seen when the tables differ; empty for results made before they were recorded.
func toolchains(rows []*Row) []Toolchain {
	var keys []string
	versions, details := map[string][]string{}, map[string][]string{}
	for _, r := range rows {
		for l := range strings.Lines(r.Toolchains) {
			f := append(strings.Split(strings.TrimRight(l, "\n"), "\t"), "", "")
			if f[0] == "" || f[1] == "" {
				continue
			}
			if _, ok := versions[f[0]]; !ok {
				keys = append(keys, f[0])
			}
			if !slices.Contains(versions[f[0]], f[1]) {
				versions[f[0]] = append(versions[f[0]], f[1])
			}
			if f[2] != "" && !slices.Contains(details[f[0]], f[2]) {
				details[f[0]] = append(details[f[0]], f[2])
			}
		}
	}
	out := []Toolchain{}
	for _, k := range keys {
		out = append(out, Toolchain{k, strings.Join(versions[k], " / "), strings.Join(details[k], " / ")})
	}
	return out
}
