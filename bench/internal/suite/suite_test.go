package suite

import (
	"os"
	"path/filepath"
	"slices"
	"testing"
)

func TestNatural(t *testing.T) {
	labels := []string{"rust-10", "c", "rust-7", "rust", "c-single", "rust-7b"}
	slices.SortFunc(labels, Natural)
	if want := []string{"c", "c-single", "rust", "rust-7", "rust-7b", "rust-10"}; !slices.Equal(labels, want) {
		t.Errorf("%v, want %v", labels, want)
	}
}

func TestSizes(t *testing.T) {
	file := filepath.Join(t.TempDir(), SizesFile)
	text := "# comment\nzstd           | 4 1      | 1 1      | all | 4 1\nfasta | 100 | 10 | go\n"
	if err := os.WriteFile(file, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	s, err := ReadSizes(file, "fasta")
	if err != nil || s != (Sizes{"100", "10", "go", "-"}) {
		t.Fatalf("%+v %v", s, err)
	}
	if !s.In("eco-single", "c-eco-single") || s.In("single", "c-eco-single") || !s.In("eco-multi", "rust-x-eco") || s.In("multi", "rust-eco") || s.In("all", "rust-eco") {
		t.Error("tables of the eco programs")
	}
	if !s.In("single", "go") || s.In("multi", "go") || !s.In("multi", "rust") || !s.In("single", "c-single") || !s.In("opt", "c-opt") || s.In("all", "c-opt") {
		t.Error("tables of the programs")
	}
	if got := s.Tables(); !slices.Equal(got, [][2]string{{"multi", "100"}, {"single", "10"}, {"eco-multi", "100"}, {"eco-single", "10"}}) {
		t.Errorf("tables %v", got)
	}
	if z, _ := ReadSizes(file, "zstd"); !slices.Equal(z.Tables(), [][2]string{{"all", "4 1"}, {"opt", "4 1"}, {"eco-multi", "4 1"}}) || !z.In("eco-multi", "c-eco-single") {
		t.Errorf("zstd %+v", z)
	}
	if _, err := ReadSizes(file, "nbody"); err == nil {
		t.Error("nbody: no error")
	}
	if err := WriteSizes(file, "fasta", Sizes{"200", "20", "go", "200"}); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(file)
	if want := "# comment\nzstd           | 4 1      | 1 1      | all | 4 1\nfasta          | 200      | 20       | go  | 200\n"; string(b) != want {
		t.Errorf("%q", b)
	}
}

func TestPrograms(t *testing.T) {
	root := t.TempDir()
	for _, d := range []string{"a/single/go", "a/multi/go-x", "a/eco-single/go", "a/eco-multi/go", "a/eco-multi/go-x", "b/eco-multi/c", "c/bin"} {
		if err := os.MkdirAll(filepath.Join(root, "algos", d), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	if got := Algorithms(root); !slices.Equal(got, []string{"a", "b"}) {
		t.Errorf("algorithms %v", got)
	}
	a, _ := Open(root, "a")
	var labels []string
	for _, p := range a.Programs("go", Selection{}) {
		labels = append(labels, p.Label)
		if LangOf(p.Label) != "go" {
			t.Errorf("language of %s", p.Label)
		}
	}
	if want := []string{"go-single", "go-x", "go-eco-single", "go-eco", "go-x-eco"}; !slices.Equal(labels, want) {
		t.Errorf("labels %v, want %v", labels, want)
	}
}

func TestLibraryPrograms(t *testing.T) {
	root := t.TempDir()
	// A build output (target/) left next to the libraries is not one of them.
	for _, d := range []string{"a/single/c/src", "a/eco-single/c/jansson", "a/eco-single/c/json-c", "a/eco-single/c/target",
		"a/eco-multi/c/libuv"} {
		if err := os.MkdirAll(filepath.Join(root, "algos", d), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	// A program with a subfolder of its own stays a program; a hidden file does not make one.
	os.WriteFile(filepath.Join(root, "algos/a/single/c/main.c"), nil, 0o644)
	os.WriteFile(filepath.Join(root, "algos/a/eco-single/c/.DS_Store"), nil, 0o644)
	a, _ := Open(root, "a")
	var labels []string
	for _, p := range a.Programs("c", Selection{}) {
		labels = append(labels, p.Label)
		if LangOf(p.Label) != "c" {
			t.Errorf("language of %s", p.Label)
		}
	}
	if want := []string{"c-single", "c-jansson-eco-single", "c-json-c-eco-single", "c-libuv-eco"}; !slices.Equal(labels, want) {
		t.Errorf("labels %v, want %v", labels, want)
	}
}
