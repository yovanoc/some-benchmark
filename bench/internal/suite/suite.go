// Package suite describes the benchmarks of algos/: the algorithms, the programs of each language,
// the programs built into ALGO/bin/ (LABEL.run) and the sizes of bench-sizes.txt.
//
// Layout of an algorithm: ALGO/single/LANG holds the program of the single-thread table in each
// language (label LANG-single), ALGO/multi/LABEL every other program (label = directory name,
// language = its first word: multi/rust-7 is rust-7, multi/tenor-threads is tenor), and
// ALGO/opt/LANG the program of the optimized table (label LANG-opt): the "langage pur" category.
// The "écosystème" category has ALGO/eco-single/LANG (label LANG-eco-single) and
// ALGO/eco-multi/LABEL (label LABEL-eco: eco-multi/rust is rust-eco). A cell with several
// libraries has a subfolder per library instead (eco-single/java/jackson is java-jackson-eco-single).
// One directory per program, with its optional build files: build (C), libs (Zig), nimflags, require (Go), packages (C#),
// maven (Java).
package suite

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
)

// Root returns the nearest directory above dir (included) that holds algos/ and bench-sizes.txt.
func Root(dir string) (string, error) {
	dir, err := filepath.EvalSymlinks(dir)
	if err != nil {
		return "", err
	}
	for {
		if fi, err := os.Stat(filepath.Join(dir, "algos")); err == nil && fi.IsDir() {
			if _, err := os.Stat(filepath.Join(dir, SizesFile)); err == nil {
				return dir, nil
			}
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			return "", errors.New("no directory with algos/ and " + SizesFile + " above the working directory")
		}
		dir = parent
	}
}

// TableDirs are the table directories of an algorithm.
var TableDirs = []string{"single", "multi", "opt", "eco-single", "eco-multi"}

// Algorithms lists the directories of root/algos that hold one of the TableDirs.
func Algorithms(root string) []string {
	dirs, _ := filepath.Glob(filepath.Join(root, "algos", "*"))
	var out []string
	for _, d := range dirs {
		for _, t := range TableDirs {
			if fi, err := os.Stat(filepath.Join(d, t)); err == nil && fi.IsDir() {
				out = append(out, filepath.Base(d))
				break
			}
		}
	}
	return out
}

// Algo is one algorithm: its directory, the directory of its builds (ALGO/bin, not committed) and
// the directory of its last results (results/ALGO at the root, committed).
type Algo struct {
	Name, Dir, Bin, Results string
}

// Open returns the algorithm name of root/algos.
func Open(root, name string) (*Algo, error) {
	dir := filepath.Join(root, "algos", name)
	if fi, err := os.Stat(dir); name == "" || err != nil || !fi.IsDir() {
		return nil, fmt.Errorf("unknown algorithm: %s", name)
	}
	return &Algo{Name: name, Dir: dir, Bin: filepath.Join(dir, "bin"), Results: filepath.Join(root, "results", name)}, nil
}

// Selection keeps some programs: FILTER (a regular expression on labels) and LANGS (languages).
type Selection struct {
	Filter *regexp.Regexp // nil: every label
	Langs  []string       // empty: every language
}

// Label says whether the label passes the filter.
func (s Selection) Label(label string) bool { return s.Filter == nil || s.Filter.MatchString(label) }

// Lang says whether the language is selected.
func (s Selection) Lang(lang string) bool { return len(s.Langs) == 0 || slices.Contains(s.Langs, lang) }

// LangOf is the language of a label: its first word (tenor-threads is tenor, c-3 is c).
func LangOf(label string) string {
	lang, _, _ := strings.Cut(label, "-")
	return lang
}

// Program is the source directory of a program and its label.
type Program struct {
	Dir, Label string
}

// Programs lists the programs of a language whose label passes the filter: single/LANG, opt/LANG,
// multi/LANG and multi/LANG-*, then eco-single/LANG, eco-multi/LANG and eco-multi/LANG-*.
func (a *Algo) Programs(lang string, sel Selection) []Program {
	var out []Program
	add := func(dir, label string) {
		fi, err := os.Stat(dir)
		if err != nil || !fi.IsDir() {
			return
		}
		// A cell with several libraries (SPEC §3): LANG/BIB/ for each, label LANG-BIB-<table>.
		if libs := libraryDirs(dir); libs != nil {
			for _, bib := range libs {
				if l := lang + "-" + bib + strings.TrimPrefix(label, lang); sel.Label(l) {
					out = append(out, Program{filepath.Join(dir, bib), l})
				}
			}
			return
		}
		if sel.Label(label) {
			out = append(out, Program{dir, label})
		}
	}
	add(filepath.Join(a.Dir, "single", lang), lang+"-single")
	add(filepath.Join(a.Dir, "opt", lang), lang+"-opt")
	add(filepath.Join(a.Dir, "multi", lang), lang)
	others, _ := filepath.Glob(filepath.Join(a.Dir, "multi", lang+"-*"))
	for _, d := range others {
		add(d, filepath.Base(d))
	}
	add(filepath.Join(a.Dir, "eco-single", lang), lang+"-eco-single")
	add(filepath.Join(a.Dir, "eco-multi", lang), lang+"-eco")
	others, _ = filepath.Glob(filepath.Join(a.Dir, "eco-multi", lang+"-*"))
	for _, d := range others {
		add(d, filepath.Base(d)+"-eco")
	}
	return out
}

// libraryDirs lists the subfolders of dir when it holds no file of its own (hidden entries and build
// outputs aside, as in build's fingerprint: target/, bin/): the programs of a cell with several
// libraries. Otherwise nil: dir is a program.
func libraryDirs(dir string) []string {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil
	}
	var libs []string
	for _, e := range entries {
		switch {
		case strings.HasPrefix(e.Name(), "."), e.IsDir() && (e.Name() == "target" || e.Name() == "bin"):
		case !e.IsDir():
			return nil
		default:
			libs = append(libs, e.Name())
		}
	}
	return libs
}

// Run is a program built into ALGO/bin/: its label and the command line that starts it, without
// arguments (ALGO/bin/LABEL.run).
type Run struct {
	Label, Command string
}

// Argv is the command line split into words, followed by args.
func (r Run) Argv(args string) []string {
	return append(strings.Fields(r.Command), strings.Fields(args)...)
}

// Built says whether anything is built for the algorithm.
func (a *Algo) Built() bool {
	runs, _ := filepath.Glob(filepath.Join(a.Bin, "*.run"))
	return len(runs) > 0
}

// Runs lists the built programs that the selection keeps, in natural order of their labels.
func (a *Algo) Runs(sel Selection) ([]Run, error) {
	files, err := filepath.Glob(filepath.Join(a.Bin, "*.run"))
	if err != nil {
		return nil, err
	}
	var runs []Run
	for _, f := range files {
		label := strings.TrimSuffix(filepath.Base(f), ".run")
		if !sel.Label(label) || !sel.Lang(LangOf(label)) {
			continue
		}
		text, err := os.ReadFile(f)
		if err != nil {
			return nil, err
		}
		runs = append(runs, Run{label, strings.TrimRight(string(text), "\r\n")})
	}
	slices.SortStableFunc(runs, func(x, y Run) int { return Natural(x.Label, y.Label) })
	return runs, nil
}

// Natural compares two strings with their runs of digits as numbers (rust-7 before rust-10).
func Natural(a, b string) int {
	for a != "" && b != "" {
		da, db := digits(a), digits(b)
		if da > 0 && db > 0 {
			na, nb := strings.TrimLeft(a[:da], "0"), strings.TrimLeft(b[:db], "0")
			if c := len(na) - len(nb); c != 0 {
				return c
			}
			if c := strings.Compare(na, nb); c != 0 {
				return c
			}
			a, b = a[da:], b[db:]
			continue
		}
		if a[0] != b[0] {
			return int(a[0]) - int(b[0])
		}
		a, b = a[1:], b[1:]
	}
	return len(a) - len(b)
}

func digits(s string) int {
	n := 0
	for n < len(s) && s[n] >= '0' && s[n] <= '9' {
		n++
	}
	return n
}
