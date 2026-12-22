package main

import (
	"os"
	"path/filepath"
	"slices"
	"testing"

	"somebenchmark/bench/internal/suite"
)

// clearResults erases every result of the algorithm but the profiles of make foreign, which are
// checked against their fingerprints and made again only when out of date.
func TestClearResultsKeepsProfiles(t *testing.T) {
	dir := t.TempDir()
	for _, f := range []string{"foreign.json", "foreign-fp.json", "results-multi-cpu3.json", "results-single-cpu3.md"} {
		if err := os.WriteFile(filepath.Join(dir, f), []byte("{}"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	s := &session{config: &config{}, algo: &suite.Algo{Results: dir}}
	if err := s.clearResults(); err != nil {
		t.Fatal(err)
	}
	entries, _ := os.ReadDir(dir)
	var left []string
	for _, e := range entries {
		left = append(left, e.Name())
	}
	if want := []string{"foreign-fp.json", "foreign.json"}; !slices.Equal(left, want) {
		t.Errorf("left %v, want %v", left, want)
	}
	// No results yet: nothing to erase, no error.
	s.algo.Results = filepath.Join(dir, "none")
	if err := s.clearResults(); err != nil {
		t.Errorf("no results directory: %v", err)
	}
}
