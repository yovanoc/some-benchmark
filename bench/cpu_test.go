package main

import (
	"os"
	"testing"
)

// The threads of SPEC §7: one for single, eco-single and threadring, BENCH_CPU for the others,
// with the results still named after the run's BENCH_CPU.
func TestTableCPU(t *testing.T) {
	t.Setenv("BENCH_PIN", "0")
	t.Setenv("BENCH_CPU", "3")
	t.Setenv("JAVA_TOOL_OPTIONS", "-Xss1m")
	for _, name := range []string{"OMP_NUM_THREADS", "RAYON_NUM_THREADS", "GOMAXPROCS", "TOKIO_WORKER_THREADS", "DOTNET_PROCESSOR_COUNT"} {
		t.Setenv(name, "")
	}
	c := &config{}
	if err := c.setupCPU(); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct{ algo, table, want string }{
		{"fasta", "multi", "3"}, {"fasta", "single", "1"}, {"fasta", "opt", "3"},
		{"regexredux", "eco-multi", "3"}, {"regexredux", "eco-single", "1"},
		{"threadring", "all", "1"}, {"threadring", "eco-multi", "1"}, {"virtualthreads", "all", "3"},
	} {
		if err := c.tableCPU(tc.algo, tc.table); err != nil {
			t.Fatal(err)
		}
		if got := os.Getenv("BENCH_CPU"); got != tc.want {
			t.Errorf("%s %s: BENCH_CPU=%s, want %s", tc.algo, tc.table, got, tc.want)
		}
		if got, want := os.Getenv("JAVA_TOOL_OPTIONS"), "-Xss1m -XX:ActiveProcessorCount="+tc.want; got != want {
			t.Errorf("%s %s: JAVA_TOOL_OPTIONS=%q, want %q", tc.algo, tc.table, got, want)
		}
		if c.cpu != 3 {
			t.Errorf("%s %s: run BENCH_CPU changed to %d", tc.algo, tc.table, c.cpu)
		}
	}
}
