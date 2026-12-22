package main

import (
	"bytes"
	"regexp"
	"testing"
)

func TestLibsTable(t *testing.T) {
	var out bytes.Buffer
	if err := libsTable(&out, "../algos"); err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{`(?m)^algo\s+tableau\s+programme\s+bibliothèques$`,
		`(?m)^bignums\s+eco-single\s+rust-eco-single\s+num-bigint, \(num-traits\)$`,
		`(?m)^threadring\s+eco-multi\s+rust-eco\s+tokio$`, `(?m)^zstd\s+eco-single\s+java-eco-single\s+zstd-jni$`} {
		if !regexp.MustCompile(want).Match(out.Bytes()) {
			t.Errorf("no line %s in\n%s", want, out.String())
		}
	}
	if regexp.MustCompile(`(?m)^fasta\s`).Match(out.Bytes()) {
		t.Errorf("fasta uses only standard libraries:\n%s", out.String())
	}
}
