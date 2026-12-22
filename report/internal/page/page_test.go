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
	base := filepath.Join(root, "results/revcomp/results")
	os.MkdirAll(filepath.Dir(base), 0o755)
	os.MkdirAll(filepath.Join(root, "algos/revcomp/multi"), 0o755)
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
		"algos/fasta/opt/tenor/Fasta.tenor", "algos/fasta/opt/tenor/Symbol.tenor", "algos/fasta/multi/tenor-x/A.tenor",
		"algos/fasta/eco-single/go/main.go", "algos/fasta/eco-multi/rust-x/src/main.rs", "algos/fasta/eco-multi/rust-x/Cargo.toml",
		"algos/fasta/eco-single/c/json-c/main.c", "algos/fasta/eco-single/c/.DS_Store", "algos/fasta/eco-multi/c/libuv/main.c"}
	content := func(p string) string {
		if strings.HasSuffix(p, "Fasta.tenor") {
			return "public static void main(String[] a) {}"
		}
		return ""
	}
	got := sourcePaths("fasta", files, content)
	want := map[string]Source{"c-single": {"algos/fasta/single/c/main.c", false}, "rust": {"algos/fasta/multi/rust/src/main.rs", false},
		"tenor-opt": {"algos/fasta/opt/tenor/Fasta.tenor", false}, "tenor-x": {"algos/fasta/multi/tenor-x/A.tenor", false},
		"go-eco-single": {"algos/fasta/eco-single/go/main.go", false}, "rust-x-eco": {"algos/fasta/eco-multi/rust-x/src/main.rs", false},
		"c-json-c-eco-single": {"algos/fasta/eco-single/c/json-c/main.c", false}, "c-libuv-eco": {"algos/fasta/eco-multi/c/libuv/main.c", false}}
	if len(got) != len(want) {
		t.Fatalf("%v", got)
	}
	for k, v := range want {
		if got[k] != v {
			t.Errorf("%s: %v, want %v", k, got[k], v)
		}
	}
}

// The écosystème results go to their own tables, never into the langage pur ones.
func TestEcoTables(t *testing.T) {
	root := t.TempDir()
	bin := filepath.Join(root, "results/zstd")
	os.MkdirAll(bin, 0o755)
	for table, label := range map[string]string{"eco-single": "c-eco-single", "eco-multi": "c-eco"} {
		os.MkdirAll(filepath.Join(root, "algos/zstd", table), 0o755)
		os.WriteFile(filepath.Join(bin, "results-"+table+"-cpu8.json"),
			[]byte(`{"results":[{"name":"`+label+`","measurements":[{"exit_code":0}]}]}`), 0o644)
	}
	d, err := Build(root, "8")
	if err != nil {
		t.Fatal(err)
	}
	tb := d.Tables
	if len(tb.Multi)+len(tb.Single)+len(tb.Opt) != 0 || len(tb.EcoSingle) != 1 || len(tb.EcoMulti) != 1 ||
		tb.EcoSingle[0].Programs[0].Name != "c-eco-single" || tb.EcoMulti[0].Programs[0].Lang != "c" {
		t.Fatalf("%+v", tb)
	}
	if k := tableKeys(map[string]any{"eco-single": 0, "opt": 0, "eco-multi": 0, "multi": 0}); !slices.Equal(k, []string{"multi", "opt", "eco-multi", "eco-single"}) {
		t.Errorf("order %v", k)
	}
}

// The results of a table whose directory was removed are not shown.
func TestRemovedTable(t *testing.T) {
	root := t.TempDir()
	bin := filepath.Join(root, "results/regexredux")
	os.MkdirAll(bin, 0o755)
	os.MkdirAll(filepath.Join(root, "algos/regexredux/eco-single"), 0o755)
	for _, table := range []string{"multi", "eco-single"} {
		os.WriteFile(filepath.Join(bin, "results-"+table+"-cpu3.json"),
			[]byte(`{"results":[{"name":"c","measurements":[{"exit_code":0}]}]}`), 0o644)
	}
	d, err := Build(root, "3")
	if err != nil {
		t.Fatal(err)
	}
	if len(d.Tables.Multi) != 0 || len(d.Tables.EcoSingle) != 1 {
		t.Fatalf("multi %d rows (want 0, its directory is gone), eco-single %d (want 1)", len(d.Tables.Multi), len(d.Tables.EcoSingle))
	}
}

// The programs that do nothing (algos/startup, SPEC §9.3) are no row of the grid: a landmark under
// each table, from the multi row for the tables on BENCH_CPU cores, the single row for the others.
func TestStartup(t *testing.T) {
	root := t.TempDir()
	for algo, tables := range map[string][]string{StartupAlgo: {"multi", "single"}, "nbody": {"single"}} {
		res := filepath.Join(root, "results", algo)
		os.MkdirAll(res, 0o755)
		for _, table := range tables {
			os.MkdirAll(filepath.Join(root, "algos", algo, table), 0o755)
			label := "c"
			if table == "single" {
				label = "c-single"
			}
			os.WriteFile(filepath.Join(res, "results-"+table+"-cpu3.json"),
				[]byte(`{"results":[{"name":"`+label+`","measurements":[{"exit_code":0,"time_wall_clock":{"value":0.001}}]}]}`), 0o644)
		}
	}
	d, err := Build(root, "3")
	if err != nil {
		t.Fatal(err)
	}
	if len(d.Tables.Multi) != 0 || len(d.Tables.Single) != 1 || d.Tables.Single[0].Algo != "nbody" {
		t.Fatalf("grid: multi %d rows, single %+v; want no startup row", len(d.Tables.Multi), d.Tables.Single)
	}
	for table, label := range map[string]string{"multi": "c", "opt": "c", "eco-multi": "c", "single": "c-single", "eco-single": "c-single"} {
		if r := d.Startup[table]; r == nil || r.Programs[0].Name != label {
			t.Errorf("startup of %s: %+v, want the row of %s", table, r, label)
		}
	}
}

// In the opt table, the witnesses (SPEC §5.4) leave the programs of the row, and an opt program
// that is not faster than them is out of the ranking, with the reason.
func TestOptWitnesses(t *testing.T) {
	root := t.TempDir()
	res := filepath.Join(root, "results/nbody")
	os.MkdirAll(res, 0o755)
	os.MkdirAll(filepath.Join(root, "algos/nbody/opt"), 0o755)
	m := `"measurements":[{"exit_code":0,"time_wall_clock":{"value":1}}]`
	os.WriteFile(filepath.Join(res, "results-opt-cpu3.json"), []byte(`{"metadata":{"witnesses":["go-single","rust-single"],"opt_check":[
		{"program":"go-opt","witness":"go-single","ratio":0.99,"ci95_low":0.97,"ci95_high":1.01,"status":"not-faster"},
		{"program":"rust-opt","witness":"rust-single","ratio":0.8,"ci95_low":0.78,"ci95_high":0.82,"status":"faster"}]},
		"results":[{"name":"go-opt",`+m+`},{"name":"go-single",`+m+`},{"name":"rust-opt",`+m+`},{"name":"rust-single",`+m+`}]}`), 0o644)
	os.WriteFile(filepath.Join(res, "results-opt-cpu3.failed"), []byte("c-single\texit code 1\n"), 0o644)
	d, err := Build(root, "3")
	if err != nil {
		t.Fatal(err)
	}
	r := d.Tables.Opt[0]
	var names, wit []string
	for _, p := range r.Programs {
		names = append(names, p.Name)
	}
	for _, p := range r.Witnesses {
		wit = append(wit, p.Name)
	}
	if !slices.Equal(names, []string{"go-opt", "rust-opt"}) || !slices.Equal(wit, []string{"go-single", "rust-single"}) || len(r.Slow) != 0 {
		t.Fatalf("programs %v, witnesses %v, unmeasured %d", names, wit, len(r.Slow))
	}
	if g := r.Programs[0]; !strings.HasPrefix(g.Excluded, "Non conforme") || !strings.Contains(g.Excluded, "0,99 × le temps de go-single (IC 95 % 0,97 – 1,01)") {
		t.Errorf("go-opt: excluded %q", g.Excluded)
	}
	if p := r.Programs[1]; p.Excluded != "" || !strings.HasPrefix(p.Opt, "Conforme") {
		t.Errorf("rust-opt: excluded %q, opt %q", p.Excluded, p.Opt)
	}
}
