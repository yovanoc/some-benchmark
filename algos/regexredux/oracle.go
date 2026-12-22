// Oracle for regexredux (SPEC.md, annex A.11): reads the output of fasta on stdin and prints, byte
// for byte, what every regexredux program must print. Written from the annex alone, with Go's
// regexp package doing the matching and replacing, to check expected.txt and expected-sha256.txt.
//
// Run from the repository root:
//
//	go run algos/regexredux/oracle.go < algos/regexredux/input.txt
package main

import (
	"fmt"
	"io"
	"os"
	"regexp"
)

func main() {
	input, err := io.ReadAll(os.Stdin)
	if err != nil {
		panic(err)
	}
	seq := regexp.MustCompile(">.*\n|\n").ReplaceAllLiteral(input, nil)

	for _, variant := range []string{
		"agggtaaa|tttaccct",
		"[cgt]gggtaaa|tttaccc[acg]",
		"a[act]ggtaaa|tttacc[agt]t",
		"ag[act]gtaaa|tttac[agt]ct",
		"agg[act]taaa|ttta[agt]cct",
		"aggg[acg]aaa|ttt[cgt]ccct",
		"agggt[cgt]aa|tt[acg]accct",
		"agggta[cgt]a|t[acg]taccct",
		"agggtaa[cgt]|[acg]ttaccct",
	} {
		fmt.Printf("%s %d\n", variant, len(regexp.MustCompile(variant).FindAllIndex(seq, -1)))
	}

	s := seq
	for _, iub := range [][2]string{
		{"tHa[Nt]", "<4>"},
		{"aND|caN|Ha[DS]|WaS", "<3>"},
		{"a[NSt]|BY", "<2>"},
		{"<[^>]*>", "|"},
		{`\|[^|][^|]*\|`, "-"},
	} {
		s = regexp.MustCompile(iub[0]).ReplaceAllLiteral(s, []byte(iub[1]))
	}
	fmt.Printf("\n%d\n%d\n%d\n", len(input), len(seq), len(s))
}
