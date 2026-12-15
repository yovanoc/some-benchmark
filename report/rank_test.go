package main

import (
	"encoding/json"
	"slices"
	"strings"
	"testing"

	"github.com/chromedp/chromedp"
)

// cell is what rank() of template.html gives for one language of a row.
type cell struct {
	V        float64  `json:"v"`
	Rank     int      `json:"rank"`
	Cls      string   `json:"cls"`
	Excluded []string `json:"excluded"`
	Slow     bool     `json:"slow"`
	Names    []struct {
		Name string `json:"name"`
	} `json:"names"`
	P struct {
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
		between(t, "// Best program per language in a row", "// Tooltip of a language column") +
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

func TestRank(t *testing.T) {
	cells := rank(t,
		// 0: best program per language, dense ranking on the shown values, classes.
		row(nil,
			prog("rust", "rust", 1.0), prog("c", "c", 2.0), prog("c", "c-2", 1.5),
			prog("zig", "zig", 1.5004), // shown 1.500 as C: same place
			prog("go", "go", 3), prog("java", "java", 4), prog("nim", "nim", 9)),
		// 1: exclusions: report-exclude.txt, foreign libraries, failed or missing runs.
		row(nil,
			prog("rust", "rust", 1), prog("c", "c", 2),
			prog("go", "go", 0.5, "failed", 1), prog("go", "go-2", 3),
			prog("java", "java", 0.1, "excluded", "exclu à la main"),
			prog("zig", "zig", 0.2, "foreign", map[string]any{"pct": 80, "unknown": 0, "libs": map[string]any{"libzstd": 79.5}}),
			prog("nim", "nim", 0.3, "runs", 0)),
		// 2: unmeasured languages do not affect the ranks of measured ones.
		row([]map[string]any{{"lang": "go", "name": "go"}, {"lang": "zig", "name": "zig", "failed": "exit code 3"},
			{"lang": "nim", "name": "nim", "failed": "output differs from the reference"}},
			prog("rust", "rust", 1), prog("c", "c", 2), prog("java", "java", 3)),
		// 3: every value equal: all first, none last.
		row(nil, prog("rust", "rust", 1), prog("c", "c", 1)),
	)

	c := cells[0]
	for lang, want := range map[string]struct {
		rank int
		cls  string
		name string
	}{"rust": {1, "c1", "rust"}, "c": {2, "c2", "c-2"}, "zig": {2, "c2", "zig"}, "go": {3, "c3", "go"},
		"java": {4, "", "java"}, "nim": {5, "cl", "nim"}} {
		if got := c[lang]; got.Rank != want.rank || got.Cls != want.cls || got.P.Name != want.name {
			t.Errorf("row 0 %s: %+v, want %+v", lang, got, want)
		}
	}

	c = cells[1]
	if c["go"].P.Name != "go-2" || c["go"].Rank != 3 || c["go"].Cls != "cl" {
		t.Errorf("go: a failed program is not its best one: %+v", c["go"])
	}
	for lang, reason := range map[string]string{"java": "java : exclu à la main",
		"zig": "zig : 80.0 % du temps CPU dans des bibliothèques d'autres langages : libzstd 79.5 %",
		"nim": "nim : Mesures manquantes ou en échec"} {
		if got := c[lang]; got.Rank != 0 || !slices.Equal(got.Excluded, []string{reason}) {
			t.Errorf("%s: %+v, want excluded %q", lang, got, reason)
		}
	}
	if c["rust"].Cls != "c1" || c["c"].Cls != "c2" {
		t.Errorf("rust, c: %+v %+v", c["rust"], c["c"])
	}

	c = cells[2]
	if c["rust"].Cls != "c1" || c["c"].Cls != "c2" || c["java"].Cls != "cl" || c["java"].Rank != 3 {
		t.Errorf("measured, with a language left out: %+v %+v %+v", c["rust"], c["c"], c["java"])
	}
	for _, lang := range []string{"go", "zig", "nim"} {
		if got := c[lang]; !got.Slow || got.Cls != "" || len(got.Names) != 1 || got.Names[0].Name != lang {
			t.Errorf("%s unmeasured: %+v", lang, got)
		}
	}

	c = cells[3]
	if c["rust"].Cls != "c1" || c["c"].Cls != "c1" {
		t.Errorf("all equal: %+v %+v", c["rust"], c["c"])
	}
}
