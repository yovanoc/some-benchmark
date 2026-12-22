package libs

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// expected lists the programs ("algo table/dir", dir relative to the table: LANG, LANG/BIB or the
// multi label) that use a library outside their standard library, with a word of their note: only
// écosystème programs, the langage pur ones use none. A new library or program changes it on purpose.
func expected() map[string]string {
	out := map[string]string{}
	for _, e := range []struct{ algos, tables, dirs, word string }{
		{"bignums pidigits", "eco-single", "c", "GMP"}, {"bignums pidigits", "eco-single", "rust", "num-bigint"},
		{"bignums pidigits", "eco-single", "nim", "bigints"},
		{"jsonparse jsonserialize", "eco-single", "c/jansson", "Jansson"}, {"jsonparse jsonserialize", "eco-single", "c/json-c", "json-c"},
		{"jsonparse jsonserialize", "eco-single", "c/json-glib", "json-glib"}, {"jsonparse jsonserialize", "eco-single", "rust", "serde_json"},
		{"jsonparse jsonserialize", "eco-single", "java/jackson", "Jackson"}, {"jsonparse jsonserialize", "eco-single", "java/gson", "Gson"},
		{"knucleotide", "eco-single", "c", "uthash"},
		{"zstd", "eco-single", "c rust java", "libzstd"}, {"zstd", "eco-single", "go", "klauspost"},
		{"regexredux", "eco-single", "c zig", "regex POSIX"}, {"regexredux", "eco-single", "rust", "crate regex"},
		{"regexredux", "eco-single", "nim", "paquet Nimble regex"},
		{"threadring virtualthreads", "eco-multi", "rust", "tokio"},
	} {
		for _, algo := range strings.Fields(e.algos) {
			for _, table := range strings.Fields(e.tables) {
				for _, dir := range strings.Fields(e.dirs) {
					out[algo+" "+table+"/"+dir] = e.word
				}
			}
		}
	}
	return out
}

// Every program that uses a library outside its standard library gets a note, and only those.
func TestNotesOfAllPrograms(t *testing.T) {
	const algos = "../../../algos"
	programs, err := Programs(algos)
	if err != nil {
		t.Fatal(err)
	}
	if len(programs) == 0 {
		t.Fatal("no programs found")
	}
	notes := map[string]string{}
	for _, p := range programs {
		dir, _ := filepath.Rel(filepath.Join(algos, p.Algo, p.Table), ProgramDir(algos, p.Algo, p.Table, p.Label, p.Lang))
		if p.Note != "" {
			notes[p.Algo+" "+p.Table+"/"+dir] = p.Note
		}
	}
	want := expected()
	for k, word := range want {
		if !strings.Contains(notes[k], word) {
			t.Errorf("%s: note %q, want it to contain %q", k, notes[k], word)
		}
	}
	for k := range notes {
		if _, ok := want[k]; !ok {
			t.Errorf("%s: unexpected note %q", k, notes[k])
		}
	}
	if n := notes["zstd eco-single/java"]; !strings.HasSuffix(n, "zstd-jni (JNI)") {
		t.Errorf("zstd eco-single/java: %q", n)
	}
}

// A library unknown to Libs stops the report.
func TestUnknownLibrary(t *testing.T) {
	d := t.TempDir()
	os.WriteFile(filepath.Join(d, "Cargo.toml"), []byte("[package]\nname = \"x\"\n\n[dependencies]\nrayon = \"1\"\n"), 0o644)
	if _, err := Note(d, "rust"); err == nil || !strings.Contains(err.Error(), "rayon") {
		t.Fatalf("unknown library accepted: %v", err)
	}
}

// A cell with several libraries has a program per subfolder LANG/BIB/, which ProgramDir finds again.
func TestLibraryCells(t *testing.T) {
	algos := t.TempDir()
	dirs := map[string]string{"c-single": "a/single/c", "c-gmp-eco-single": "a/eco-single/c/gmp",
		"c-mini-eco-single": "a/eco-single/c/mini", "c-uv-eco": "a/eco-multi/c/uv"}
	for _, d := range dirs {
		os.MkdirAll(filepath.Join(algos, d), 0o755)
		os.WriteFile(filepath.Join(algos, d, "main.c"), nil, 0o644)
	}
	os.WriteFile(filepath.Join(algos, "a/eco-single/c/gmp/build"), []byte("clang {src} -o {exe} -lgmp\n"), 0o644)
	os.WriteFile(filepath.Join(algos, "a/eco-single/c/.DS_Store"), nil, 0o644) // not a file of the cell
	programs, err := Programs(algos)
	if err != nil {
		t.Fatal(err)
	}
	var labels []string
	for _, p := range programs {
		labels = append(labels, p.Label)
		if got, want := ProgramDir(algos, p.Algo, p.Table, p.Label, p.Lang), filepath.Join(algos, dirs[p.Label]); got != want {
			t.Errorf("%s: directory %s, want %s", p.Label, got, want)
		}
		if (p.Label == "c-gmp-eco-single") != (p.Note != "") {
			t.Errorf("%s: note %q", p.Label, p.Note)
		}
	}
	if want := []string{"c-single", "c-gmp-eco-single", "c-mini-eco-single", "c-uv-eco"}; !slices.Equal(labels, want) {
		t.Errorf("labels %v, want %v", labels, want)
	}
}
