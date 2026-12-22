// Package libs gives the note (the † of report.html) of the programs that use a library outside
// the standard library of their language, found in the files that build them, so that none can be
// forgotten:
//   - C: the -l of its build file, the .c files it compiles from include/, a header copied next
//     to its source, the POSIX regex of the C library (#include <regex.h>), uthash (#include
//     <uthash.h>, headers only);
//   - Zig: its libs file, the POSIX regex of the C library (extern fn regcomp);
//   - Rust: the [dependencies] of its Cargo.toml;
//   - Go: the -l of its #cgo LDFLAGS, and imports outside the standard library (a dot in the path);
//   - Java: its maven file, and java.lang.foreign lookups of "libX";
//   - C#: the "libX" of its DllImport;
//   - Nim: its nimble file (Nimble packages; regex is nim-regex), its passL -l and the <X.h>
//     headers of its importc.
//
// Tenor is not scanned: its programs import only their standard library. A library
// missing from Libs is an error: add it there, with what the standard library lacks.
package libs

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"
)

// Lib describes a library: what the standard library lacks, the text of the note, and whether it
// is written in C (other languages then say how they call it).
type Lib struct {
	Gap  string
	Text string
	InC  bool
}

// Libs maps each known library to its description; nil marks a companion of another library of
// the program, without a note of its own.
var Libs = map[string]*Lib{
	"gmp":                                {"de grands entiers", "GMP (bibliothèque C tierce)", true},
	"num-bigint":                         {"de grands entiers", "crate num-bigint (bibliothèque tierce)", false},
	"num-traits":                         nil,
	"bigints":                            {"de grands entiers", "paquet Nimble bigints (bibliothèque tierce)", false},
	"jansson":                            {"de JSON", "Jansson (bibliothèque C tierce)", true},
	"json-c":                             {"de JSON", "json-c (bibliothèque C tierce)", true},
	"json-glib-1.0":                      {"de JSON", "json-glib (bibliothèque C tierce, sur GLib)", true},
	"gio-2.0":                            nil,
	"gobject-2.0":                        nil,
	"glib-2.0":                           nil,
	"serde_json":                         {"de JSON", "serde_json (bibliothèque tierce)", false},
	"serde":                              nil,
	"jackson":                            {"de JSON", "Jackson (bibliothèque tierce)", false},
	"gson":                               {"de JSON", "Gson (bibliothèque tierce)", false},
	"uthash":                             {"de table de hachage", "uthash (en-têtes C tiers)", true},
	"regex-libc":                         {"d'expressions régulières", "regex POSIX de la libc (glibc)", true},
	"regex":                              {"d'expressions régulières", "crate regex (bibliothèque tierce)", false},
	"nim-regex":                          {"d'expressions régulières", "paquet Nimble regex (bibliothèque tierce)", false},
	"zstd":                               {"de zstd", "libzstd (bibliothèque C de référence)", true},
	"zstd-jni":                           {"de zstd", "libzstd (bibliothèque C de référence), appelée par zstd-jni (JNI)", false},
	"github.com/klauspost/compress/zstd": {"de zstd", "klauspost/compress/zstd (bibliothèque tierce, en Go)", false},
	"tokio":                              {"de tâches légères", "runtime tokio (bibliothèque tierce)", false},
}

// cCall says how each language calls a library written in C (added to the note).
var cCall = map[string]string{"zig": "lien direct", "go": "cgo", "java": "java.lang.foreign",
	"csharp": "P/Invoke", "nim": "un paquet Nimble"}

// system lists the libraries every program may link (the C library and the system's) and the
// headers of the C library.
var system = map[string]bool{"m": true, "pthread": true, "omp": true, "c": true, "dl": true, "rt": true,
	"stdlib": true, "stdio": true, "string": true, "stdint": true, "math": true, "time": true, "unistd": true}

var (
	reLink      = regexp.MustCompile(`(?:^|\s)-l(\w[\w.+-]*)`)
	reIncludeC  = regexp.MustCompile(`include/(\w+)\.c\b`)
	reRegexH    = regexp.MustCompile(`#include\s*<regex\.h>`)
	reUthashH   = regexp.MustCompile(`#include\s*<uthash\.h>`)
	reRegcomp   = regexp.MustCompile(`extern fn regcomp\b`)
	reDeps      = regexp.MustCompile(`(?ms)^\[dependencies\]\n(.*?)(?:^\[|\z)`)
	reDepName   = regexp.MustCompile(`(?m)^([\w-]+)\s*=`)
	reCgo       = regexp.MustCompile(`#cgo\b[^:\n]*LDFLAGS:(.*)`)
	reGoImport  = regexp.MustCompile(`(?m)^\s*(?:import\s+)?(?:\w+\s+)?"(\w[\w-]*\.[\w.-]+/[^"]*)"`)
	reJavaLib   = regexp.MustCompile(`libraryLookup\("lib(\w+)`)
	reDllImport = regexp.MustCompile(`\[(DllImport|LibraryImport)\b`)
	reQuotedLib = regexp.MustCompile(`"lib(\w+)"`)
	rePassL     = regexp.MustCompile(`passL:\s*"([^"]*)"`)
	reHeader    = regexp.MustCompile(`"<(\w+)\.h>"`)
)

func read(path string) string {
	b, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	return string(b)
}

// sources concatenates the files of d with one of the extensions, in name order.
func sources(d string, exts ...string) string {
	entries, err := os.ReadDir(d)
	if err != nil {
		return ""
	}
	var b strings.Builder
	for _, e := range entries {
		if !e.IsDir() && slices.Contains(exts, filepath.Ext(e.Name())) {
			b.WriteString(read(filepath.Join(d, e.Name())))
		}
	}
	return b.String()
}

func groups(re *regexp.Regexp, s string) []string {
	var out []string
	for _, m := range re.FindAllStringSubmatch(s, -1) {
		out = append(out, m[1])
	}
	return out
}

// Found returns the libraries the program of directory d uses, as keys of Libs (or unknown names),
// in the order they are found.
func Found(d, lang string) []string {
	var out []string
	switch lang {
	case "c":
		build := read(filepath.Join(d, "build"))
		out = append(out, groups(reLink, build)...)
		out = append(out, groups(reIncludeC, build)...)
		headers, _ := filepath.Glob(filepath.Join(d, "*.h"))
		sort.Strings(headers)
		for _, h := range headers {
			out = append(out, strings.TrimSuffix(filepath.Base(h), ".h"))
		}
		code := sources(d, ".c")
		if reRegexH.MatchString(code) {
			out = append(out, "regex-libc")
		}
		if reUthashH.MatchString(code) {
			out = append(out, "uthash")
		}
	case "zig":
		out = append(out, strings.Fields(read(filepath.Join(d, "libs")))...)
		if reRegcomp.MatchString(sources(d, ".zig")) {
			out = append(out, "regex-libc")
		}
	case "rust":
		if m := reDeps.FindStringSubmatch(read(filepath.Join(d, "Cargo.toml"))); m != nil {
			out = append(out, groups(reDepName, m[1])...)
		}
	case "go":
		code := sources(d, ".go")
		for _, flags := range groups(reCgo, code) {
			out = append(out, groups(reLink, flags)...)
		}
		out = append(out, groups(reGoImport, code)...)
	case "java":
		for a := range strings.FieldsSeq(read(filepath.Join(d, "maven"))) {
			for _, lib := range []string{"jackson", "gson", "zstd-jni"} {
				if strings.Contains(a, lib) {
					a = lib
				}
			}
			out = append(out, a)
		}
		out = append(out, groups(reJavaLib, sources(d, ".java"))...)
	case "csharp":
		if code := sources(d, ".cs"); reDllImport.MatchString(code) {
			out = append(out, groups(reQuotedLib, code)...)
		}
	case "nim":
		for _, l := range strings.Split(read(filepath.Join(d, "nimble")), "\n") {
			if f := strings.Fields(l); len(f) > 0 {
				if f[0] == "regex" { // nim-regex, not the crate
					f[0] = "nim-regex"
				}
				out = append(out, f[0])
			}
		}
		code := sources(d, ".nim")
		for _, flags := range groups(rePassL, code) {
			out = append(out, groups(reLink, flags)...)
		}
		if strings.Contains(code, "importc") {
			out = append(out, groups(reHeader, code)...)
		}
	}
	var seen []string
	for _, lib := range out {
		if !system[lib] && !slices.Contains(seen, lib) {
			seen = append(seen, lib)
		}
	}
	return seen
}

// Note returns the note of the program of directory d, or "" if it uses only its standard library.
// A library missing from Libs is an error.
func Note(d, lang string) (string, error) {
	found := Found(d, lang)
	var unknown []string
	for _, lib := range found {
		if _, ok := Libs[lib]; !ok {
			unknown = append(unknown, lib)
		}
	}
	if len(unknown) > 0 {
		return "", fmt.Errorf("%s: library not in libs.Libs (report/internal/libs): %s", d, strings.Join(unknown, ", "))
	}
	var parts []string
	for _, name := range found {
		lib := Libs[name]
		if lib == nil {
			continue
		}
		text := lib.Text
		if call, ok := cCall[lang]; ok && lib.InC {
			text += ", appelée par " + call
		}
		parts = append(parts, text)
	}
	if len(parts) == 0 {
		return "", nil
	}
	// The library alone: that it is not the standard library goes without saying.
	return strings.Join(parts, " ; "), nil
}

// ProgramDir returns the directory of a program: ALGO/single/LANG, ALGO/opt/LANG,
// ALGO/eco-single/LANG, ALGO/multi/LABEL or ALGO/eco-multi/DIR (label DIR-eco), or LANG/BIB/ in a
// cell with several libraries (see Programs).
func ProgramDir(algos, algo, table, label, lang string) string {
	cell, cellLabel := filepath.Join(algos, algo, table, lang), lang+"-"+table
	switch table {
	case "multi":
		cellLabel = lang
	case "eco-multi":
		cellLabel = lang + "-eco"
	}
	for _, bib := range libraryDirs(cell) {
		if lang+"-"+bib+strings.TrimPrefix(cellLabel, lang) == label {
			return filepath.Join(cell, bib)
		}
	}
	switch table {
	case "multi":
		return filepath.Join(algos, algo, "multi", label)
	case "eco-multi":
		return filepath.Join(algos, algo, "eco-multi", strings.TrimSuffix(label, "-eco"))
	}
	return filepath.Join(algos, algo, table, lang)
}

// tables are the table directories, in the order of Programs; their index sorts them.
var tables = []string{"single", "multi", "opt", "eco-single", "eco-multi"}

// Program is a program of the benchmarks and the libraries outside its standard library.
type Program struct {
	Algo, Table, Label, Lang string
	Libs                     []string // keys of Libs, companions included
	Note                     string
}

// libraryDirs lists the subfolders of d when it holds no file of its own (hidden entries aside):
// the programs of a cell with several libraries. Otherwise nil: d is a program.
func libraryDirs(d string) []string {
	entries, err := os.ReadDir(d)
	if err != nil {
		return nil
	}
	var out []string
	for _, e := range entries {
		switch {
		case strings.HasPrefix(e.Name(), "."):
		case !e.IsDir():
			return nil
		default:
			out = append(out, e.Name())
		}
	}
	return out
}

// Programs lists every program of algos (ALGO/single/LANG, ALGO/multi/LABEL, ALGO/opt/LANG,
// ALGO/eco-single/LANG, ALGO/eco-multi/DIR; a cell with several libraries has instead a program
// per subfolder LANG/BIB/, label LANG-BIB-<table>, as in SPEC.md §3), by
// algorithm, table and label, with its libraries. A library missing from Libs is an error.
func Programs(algos string) ([]Program, error) {
	dirs, err := filepath.Glob(filepath.Join(algos, "*", "*", "*"))
	if err != nil {
		return nil, err
	}
	var out []Program
	for _, d := range dirs {
		table := filepath.Base(filepath.Dir(d))
		if fi, err := os.Stat(d); err != nil || !fi.IsDir() || !slices.Contains(tables, table) {
			continue
		}
		name := filepath.Base(d)
		lang, _, _ := strings.Cut(name, "-")
		label := name
		switch table {
		case "eco-multi":
			label = name + "-eco"
		case "single", "opt", "eco-single":
			label = lang + "-" + table
		}
		algo := filepath.Base(filepath.Dir(filepath.Dir(d)))
		progs := [][2]string{{d, label}}
		if bibs := libraryDirs(d); bibs != nil {
			progs = nil
			for _, bib := range bibs {
				progs = append(progs, [2]string{filepath.Join(d, bib), lang + "-" + bib + strings.TrimPrefix(label, lang)})
			}
		}
		for _, p := range progs {
			note, err := Note(p[0], lang)
			if err != nil {
				return nil, err
			}
			out = append(out, Program{Algo: algo, Table: table, Label: p[1], Lang: lang, Libs: Found(p[0], lang), Note: note})
		}
	}
	sort.SliceStable(out, func(i, j int) bool {
		a, b := out[i], out[j]
		if a.Algo != b.Algo {
			return a.Algo < b.Algo
		}
		if a.Table != b.Table {
			return slices.Index(tables, a.Table) < slices.Index(tables, b.Table)
		}
		return a.Label < b.Label
	})
	return out, nil
}
