package main

import (
	"encoding/json"
	"math"
	"slices"
	"strings"
	"testing"

	"github.com/chromedp/chromedp"
)

// cell is what rank() of template.html gives for one language of a row.
type cell struct {
	V        float64   `json:"v"`
	Rank     int       `json:"rank"`
	Cls      string    `json:"cls"`
	Excluded []string  `json:"excluded"`
	Slow     bool      `json:"slow"`
	Failed   bool      `json:"failed"`
	Names    []string  `json:"names"`
	Exaequo  bool      `json:"exaequo"`
	CI       []float64 `json:"ci"`
	P        struct {
		Name string `json:"name"`
	} `json:"p"`
}

// between returns the text of template.html from start (included) to end (excluded).
func between(t *testing.T, start, end string) string {
	s := string(template)
	i := strings.Index(s, start)
	j := strings.Index(s[max(i, 0):], end)
	if i < 0 || j < 0 {
		t.Fatalf("template.html: %q ... %q not found", start, end)
	}
	return s[i : i+j]
}

// rank runs rank(row, 'wall') of template.html in Chrome on each row and returns its cells.
func rank(t *testing.T, rows ...map[string]any) []map[string]cell {
	in, _ := json.Marshal(rows)
	script := "(() => {\nconst D = {maxTime: 10};\n" +
		between(t, "const METRIC = {", "const esc = ") +
		between(t, "// Statistics of SPEC §10", "// Tooltip of a language column") +
		"\nreturn JSON.stringify(" + string(in) + ".map(r => rank(r, 'wall')));\n})()"
	out, err := chromedp.Run(browser(t), chromedp.Evaluate[string](script))
	if err != nil {
		t.Fatal(err)
	}
	var cells []map[string]cell
	if err := json.Unmarshal([]byte(out), &cells); err != nil {
		t.Fatalf("%v: %s", err, out)
	}
	return cells
}

func prog(lang, name string, wall float64, extra ...any) map[string]any {
	p := map[string]any{"lang": lang, "name": name, "wall": wall, "runs": 5, "failed": 0}
	for i := 0; i+1 < len(extra); i += 2 {
		p[extra[i].(string)] = extra[i+1]
	}
	return p
}

func row(slow []map[string]any, progs ...map[string]any) map[string]any {
	if slow == nil {
		slow = []map[string]any{}
	}
	return map[string]any{"algo": "zstd", "programs": progs, "slow": slow}
}

// runs is n runs alternating between the values given, as the rounds of a program.
func runs(n int, values ...float64) []float64 {
	out := make([]float64, n)
	for i := range out {
		out[i] = values[i%len(values)]
	}
	return out
}

func TestRank(t *testing.T) {
	cells := rank(t,
		// 0: one cell per language; the libraries of a language make one cell, their geometric mean
		// (SPEC §10.2); competition ranks, a cell under 3 % above the previous one tied with it.
		row(nil,
			prog("rust", "rust", 1.0), prog("c", "c-jansson", 2.0), prog("c", "c-json-c", 1.5),
			prog("zig", "zig", 1.5), prog("tenor", "tenor", 1.53), // tenor tied with zig (2 %)
			prog("go", "go", 3), prog("java", "java", 4), prog("nim", "nim", 9)),
		// 1: no cell when one program of the language is out of the ranking: report-exclude.txt,
		// foreign libraries, failed or missing runs.
		row(nil,
			prog("rust", "rust", 1), prog("c", "c", 2),
			prog("go", "go", 0.5, "failed", 1), prog("go", "go-2", 3),
			prog("java", "java", 0.1, "excluded", "exclu à la main"),
			prog("zig", "zig", 0.2, "foreign", map[string]any{"pct": 80, "unknown": 0, "libs": map[string]any{"libzstd": 79.5}}),
			prog("nim", "nim", 0.3, "runs", 0)),
		// 2: a language left out (slow or failed) is last, no measured one is.
		row([]map[string]any{{"lang": "go", "name": "go"}, {"lang": "zig", "name": "zig", "failed": "exit code 3"},
			{"lang": "nim", "name": "nim", "failed": "output differs from the reference"}},
			prog("rust", "rust", 1), prog("c", "c", 2), prog("java", "java", 3)),
		// 3: every value equal: all first, none last.
		row(nil, prog("rust", "rust", 1), prog("c", "c", 1)),
		// 4: the runs of each round, paired by round (§10.3): c is 4.5 % slower at the median and slow
		// when rust is fast, so that the interval of the ratio
		// contains 1 (tied); go is 10 % slower and steady (not tied).
		row(nil, prog("rust", "rust", 1.1, "w", runs(30, 1.0, 1.2)), prog("c", "c", 1.15, "w", runs(30, 1.25, 1.05)),
			prog("go", "go", 1.27, "w", runs(30, 1.27))),
	)

	c := cells[0]
	for lang, want := range map[string]struct {
		rank    int
		cls     string
		exaequo bool
		v       float64
	}{"rust": {1, "c1", false, 1}, "zig": {2, "c2", true, 1.5}, "tenor": {2, "c2", true, 1.53}, "c": {4, "", false, math.Sqrt(3)},
		"go": {5, "", false, 3}, "java": {6, "", false, 4}, "nim": {7, "cl", false, 9}} {
		if got := c[lang]; got.Rank != want.rank || got.Cls != want.cls || got.Exaequo != want.exaequo || math.Abs(got.V-want.v) > 1e-9 {
			t.Errorf("row 0 %s: %+v, want %+v", lang, got, want)
		}
	}

	c = cells[1]
	for lang, reason := range map[string]string{"java": "Exclu à la main",
		"zig": "80.0 % du temps CPU dans des bibliothèques d'autres langages : libzstd 79.5 %",
		"nim": "Mesures manquantes ou en échec", "go": "go : Mesures manquantes ou en échec"} {
		if got := c[lang]; got.Rank != 0 || !slices.Equal(got.Excluded, []string{reason}) {
			t.Errorf("%s: %+v, want excluded %q", lang, got, reason)
		}
	}
	if c["rust"].Cls != "c1" || c["c"].Cls != "cl" {
		t.Errorf("rust, c: %+v %+v", c["rust"], c["c"])
	}

	c = cells[2]
	if c["rust"].Cls != "c1" || c["c"].Cls != "c2" || c["java"].Cls != "c3" || c["java"].Rank != 3 {
		t.Errorf("measured, with a language left out: %+v %+v %+v", c["rust"], c["c"], c["java"])
	}
	if g := c["go"]; !g.Slow || g.Cls != "cl" || g.Failed || !slices.Equal(g.Names, []string{"Plus de 10 s"}) {
		t.Errorf("go slow: %+v", g)
	}
	if z := c["zig"]; !z.Failed || z.Cls != "cl" || !slices.Equal(z.Names, []string{"Échec (code de sortie 3)"}) {
		t.Errorf("zig failed: %+v", z)
	}
	if n := c["nim"]; !slices.Equal(n.Names, []string{"Échec (sortie différente de la référence)"}) {
		t.Errorf("nim failed: %+v", n)
	}

	c = cells[3]
	if c["rust"].Cls != "c1" || c["c"].Cls != "c1" {
		t.Errorf("all equal: %+v %+v", c["rust"], c["c"])
	}

	c = cells[4]
	if c["c"].Rank != 1 || !c["c"].Exaequo || c["go"].Rank != 3 || c["go"].Exaequo {
		t.Errorf("ties by the bootstrap: rust %+v, c %+v, go %+v", c["rust"], c["c"], c["go"])
	}
	// The interval of the median of 30 runs goes from the 10th to the 21st (SPEC §10.1).
	if ci := c["rust"].CI; len(ci) != 2 || ci[0] != 1.0 || ci[1] != 1.2 {
		t.Errorf("interval of the median: %v", ci)
	}
}

// The ranks of the 95 % interval of the median (binomial): 2nd to 9th of 10 runs (SPEC §9.1), 10th to
// 21st of 30, none under 6.
func TestMedianRanks(t *testing.T) {
	script := "(() => {\n" + between(t, "// Statistics of SPEC §10", "// A seeded generator") +
		"\nreturn JSON.stringify([5, 6, 10, 30].map(medianRanks));\n})()"
	out, err := chromedp.Run(browser(t), chromedp.Evaluate[string](script))
	if err != nil {
		t.Fatal(err)
	}
	if out != "[null,[1,6],[2,9],[10,21]]" {
		t.Errorf("medianRanks: %s", out)
	}
}

// score is what scores() of template.html gives for one language.
type score struct {
	G       float64 `json:"g"`
	K       int     `json:"k"`
	Slow    int     `json:"slow"`
	Partial bool    `json:"partial"`
}

// scores runs scores(rows, ranked, 'wall', tbl) of template.html in Chrome: m, the benchmarks that
// count, and the score of each language.
func scores(t *testing.T, tbl string, rows ...map[string]any) (int, map[string]score) {
	t.Helper()
	in, _ := json.Marshal(rows)
	script := "(() => {\nconst D = {maxTime: 10};\n" +
		between(t, "const METRIC = {", "const esc = ") +
		between(t, "// Statistics of SPEC §10", "// Tooltip of a language column") +
		"\nconst rows = " + string(in) + ";\nreturn JSON.stringify(scores(rows, rows.map(r => rank(r, 'wall')), 'wall', '" + tbl + "'));\n})()"
	out, err := chromedp.Run(browser(t), chromedp.Evaluate[string](script))
	if err != nil {
		t.Fatal(err)
	}
	var s struct {
		M     int              `json:"m"`
		Langs map[string]score `json:"langs"`
	}
	if err := json.Unmarshal([]byte(out), &s); err != nil {
		t.Fatalf("%v: %s", err, out)
	}
	return s.M, s.Langs
}

// The score of SPEC §10: ratios to the Rust program of the row, MAX_TIME for a program left out for
// time, a partial score (k of m) for an absent cell, no score for zstd or a row without Rust, and
// threadring and virtualthreads in the score of eco-multi only.
func TestScores(t *testing.T) {
	at := func(algo string, r map[string]any) map[string]any { r["algo"] = algo; return r }
	rows := []map[string]any{
		// nim only here; java slower than MAX_TIME (10 s), zig failed: java counts 10 s, zig is absent.
		at("fasta", row([]map[string]any{{"lang": "java", "name": "java"}, {"lang": "zig", "name": "zig", "failed": "exit code 1"}},
			prog("rust", "rust", 1), prog("c", "c", 0.5), prog("go", "go", 2), prog("nim", "nim", 1))),
		at("nbody", row(nil, prog("rust", "rust", 2), prog("c", "c", 1), prog("go", "go", 2), prog("java", "java", 4), prog("zig", "zig", 2))),
		// No score: zstd, and a row without Rust (no reference).
		at("zstd", row(nil, prog("rust", "rust", 1), prog("c", "c", 100))),
		at("mandelbrot", row(nil, prog("c", "c", 1), prog("go", "go", 1))),
	}
	m, got := scores(t, "single", rows...)
	if m != 2 {
		t.Errorf("m = %d, want 2 (fasta and nbody)", m)
	}
	for lang, want := range map[string]score{
		"rust": {1, 2, 0, false},
		"c":    {0.5, 2, 0, false},
		"go":   {math.Sqrt2, 2, 0, false},
		"java": {math.Sqrt(20), 2, 1, false}, // 10 s / 1 s, then 4 s / 2 s
		"nim":  {1, 1, 0, true},              // first of one benchmark: partial, not first of the table
		"zig":  {1, 1, 0, true},              // failed: absent, not MAX_TIME
	} {
		g := got[lang]
		if math.Abs(g.G-want.G) > 1e-9 || g.K != want.K || g.Slow != want.Slow || g.Partial != want.Partial {
			t.Errorf("%s: %+v, want %+v", lang, g, want)
		}
	}
	// threadring and virtualthreads: out of the langage pur score, the score of eco-multi.
	light := []map[string]any{
		at("threadring", row(nil, prog("rust", "rust-eco", 2), prog("go", "go-eco", 1))),
		at("virtualthreads", row(nil, prog("rust", "rust-eco", 1), prog("go", "go-eco", 4))),
	}
	if m, got := scores(t, "multi", light...); m != 0 || len(got) != 0 {
		t.Errorf("light tasks in multi: m = %d, %v, want no score", m, got)
	}
	if m, got := scores(t, "eco-multi", light...); m != 2 || math.Abs(got["go"].G-math.Sqrt2) > 1e-9 || got["go"].Partial {
		t.Errorf("light tasks in eco-multi: m = %d, go %+v, want m = 2, go x1.41 (0.5 then 4)", m, got["go"])
	}
}
