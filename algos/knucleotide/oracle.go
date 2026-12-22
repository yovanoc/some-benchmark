// Oracle for knucleotide (SPEC.md, annex A.7): reads the output of fasta on stdin and prints, byte
// for byte, what every knucleotide program must print. Written from the annex alone, to check
// expected.txt and expected-sha256.txt: the k-mers are counted in a Go map keyed by their text, not
// in the hash table the annex imposes on the langage pur programs.
//
// Run from the repository root:
//
//	go run algos/knucleotide/oracle.go < algos/knucleotide/input.txt
package main

import (
	"cmp"
	"fmt"
	"io"
	"maps"
	"os"
	"slices"
	"strings"
)

// count maps each k-mer of seq (one per position, overlapping) to its number of occurrences.
func count(seq string, k int) map[string]int {
	table := map[string]int{}
	for i := 0; i+k <= len(seq); i++ {
		table[seq[i:i+k]]++
	}
	return table
}

func main() {
	input, err := io.ReadAll(os.Stdin)
	if err != nil {
		panic(err)
	}
	// seq: the lines after the first line starting with ">THREE", up to the next '>' line or the end.
	lines := strings.Split(string(input), "\n")
	start := slices.IndexFunc(lines, func(l string) bool { return strings.HasPrefix(l, ">THREE") })
	if start < 0 {
		panic("no >THREE line on stdin")
	}
	var b strings.Builder
	for _, l := range lines[start+1:] {
		if strings.HasPrefix(l, ">") {
			break
		}
		b.WriteString(strings.ToUpper(l))
	}
	seq := b.String()
	if strings.ContainsFunc(seq, func(r rune) bool { return !strings.ContainsRune("ACGT", r) }) {
		panic("the >THREE sequence holds a letter other than A, C, G, T")
	}

	for k := 1; k <= 2; k++ {
		table := count(seq, k)
		total := len(seq) - k + 1
		// Uppercase ACGT sorts alphabetically in the order of the annex's codes A=0 < C=1 < G=2 < T=3.
		keys := slices.SortedFunc(maps.Keys(table), func(a, b string) int {
			return cmp.Or(cmp.Compare(table[b], table[a]), strings.Compare(a, b))
		})
		for _, key := range keys {
			fmt.Printf("%s %.3f\n", key, 100*float64(table[key])/float64(total))
		}
		fmt.Println()
	}
	for _, m := range []string{"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"} {
		table := count(seq, len(m))
		fmt.Printf("%d\t%s\t%d\n", table[m], m, len(table))
	}
}
