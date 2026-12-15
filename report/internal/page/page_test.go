package page

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// A report rendered elsewhere must not inherit the rendering machine's CPU.
func TestModelAndDigest(t *testing.T) {
	root := t.TempDir()
	base := filepath.Join(root, "algos/revcomp/bin/results")
	os.MkdirAll(filepath.Dir(base), 0o755)
	os.WriteFile(base+".json", []byte(`{"results":[]}`), 0o644)
	for _, want := range []struct{ model, digest string }{{"modèle CPU non renseigné", ""}, {"test CPU", strings.Repeat("a", 64)}} {
		d, err := Build(root, "")
		if err != nil {
			t.Fatal(err)
		}
		if d.Model != want.model || d.Tables.Multi[0].StdoutSha256 != want.digest {
			t.Fatalf("model %q digest %q, want %+v", d.Model, d.Tables.Multi[0].StdoutSha256, want)
		}
		os.WriteFile(base+".stdout-sha256", []byte(strings.Repeat("a", 64)), 0o644)
		os.WriteFile(base+".model", []byte("test CPU\n"), 0o644)
	}
	os.WriteFile(base+".stdout-sha256", []byte("invalid"), 0o644)
	if _, err := Build(root, ""); err == nil || !strings.Contains(err.Error(), "invalid stdout SHA-256") {
		t.Fatalf("invalid digest accepted: %v", err)
	}
}

func TestThreadringNimNote(t *testing.T) {
	root := t.TempDir()
	base := filepath.Join(root, "algos/threadring/bin/results")
	if err := os.MkdirAll(filepath.Dir(base), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(base+".json", []byte(`{"results":[{"name":"nim"}]}`), 0o644); err != nil {
		t.Fatal(err)
	}
	d, err := Build(root, "")
	if err != nil {
		t.Fatal(err)
	}
	if got := d.Tables.Multi[0].Programs[0].Note; !strings.Contains(got, "canal asynchrone implémenté") {
		t.Fatalf("missing Nim note: %q", got)
	}
}

func TestUnmeasuredStatus(t *testing.T) {
	root := t.TempDir()
	base := filepath.Join(root, "algos/demo/bin/results")
	if err := os.MkdirAll(filepath.Dir(base), 0o755); err != nil {
		t.Fatal(err)
	}
	write := func(ext, text string) {
		t.Helper()
		if err := os.WriteFile(base+ext, []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	write(".json", `{"results":[]}`)
	write(".slow", "go\nrust\n")
	write(".env", "MAX_TIME=7\nPREFLIGHT.go=failed\n")
	check := func(want string) {
		t.Helper()
		rows, _, err := tableRows(root, "multi", "")
		if err != nil || len(rows) != 1 || len(rows[0].Slow) != 2 {
			t.Fatalf("rows=%v err=%v", rows, err)
		}
		if rows[0].Slow[0].Status != "failed" || rows[0].Slow[1].Status != want {
			t.Fatalf("statuses: %+v %+v", rows[0].Slow[0], rows[0].Slow[1])
		}
	}
	check("") // old .slow mixed failures and timeouts
	write(".failed", "")
	check("timeout") // Go harness separates failures into .failed
}

func TestOptionsAndSummary(t *testing.T) {
	tool, opts := options(`env GOAMD64=v3 go build -o bin/x "./a b" -ldflags '-s -w'`)
	if tool != "go" || !slices.Equal(opts, []string{"GOAMD64=v3", "build", "-ldflags", "-s -w"}) {
		t.Fatalf("%q %q", tool, opts)
	}
	s := summary([]string{"clang -O3 -fopenmp a.c -o bin/x", "clang -O3 b.c -o bin/y -lgmp", "clang -O3 -fopenmp c.c", ""})
	if s.Tool != "clang" || !slices.Equal(s.Common, []string{"-O3", "-fopenmp"}) || !slices.Equal(s.Some, []string{"-lgmp"}) || s.Programs != 3 {
		t.Fatalf("%+v", s)
	}
	if v := variantOf("fasta-clang-3.c", "fasta", "clang"); v != "3" {
		t.Fatalf("variant %q", v)
	}
}

func TestSourcePaths(t *testing.T) {
	files := []string{"algos/fasta/single/c/main.c", "algos/fasta/multi/rust/src/main.rs", "algos/fasta/multi/rust/Cargo.toml",
		"algos/fasta/opt/tenor/Fasta.tenor", "algos/fasta/opt/tenor/Symbol.tenor", "algos/fasta/multi/tenor-x/A.tenor"}
	content := func(p string) string {
		if strings.HasSuffix(p, "Fasta.tenor") {
			return "public static void main(String[] a) {}"
		}
		return ""
	}
	got := sourcePaths("fasta", files, content)
	want := map[string]Source{"c-single": {"algos/fasta/single/c/main.c", false}, "rust": {"algos/fasta/multi/rust/src/main.rs", false},
		"tenor-opt": {"algos/fasta/opt/tenor/Fasta.tenor", false}, "tenor-x": {"algos/fasta/multi/tenor-x/A.tenor", false}}
	if len(got) != len(want) {
		t.Fatalf("%v", got)
	}
	for k, v := range want {
		if got[k] != v {
			t.Errorf("%s: %v, want %v", k, got[k], v)
		}
	}
}
