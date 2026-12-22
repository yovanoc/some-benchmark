// regex-redux, single-threaded, the plain algorithm of the single-thread table (see
// single/README.md): the whole standard input read, the headers and newlines removed, the nine
// variants counted, then the five replacements applied one after the other, with the standard
// regular expressions of the language
// (regexp).
package main

import (
	"bufio"
	"fmt"
	"io"
	"os"
	"regexp"
)

var variants = []string{
	"agggtaaa|tttaccct", "[cgt]gggtaaa|tttaccc[acg]", "a[act]ggtaaa|tttacc[agt]t",
	"ag[act]gtaaa|tttac[agt]ct", "agg[act]taaa|ttta[agt]cct", "aggg[acg]aaa|ttt[cgt]ccct",
	"agggt[cgt]aa|tt[acg]accct", "agggta[cgt]a|t[acg]taccct", "agggtaa[cgt]|[acg]ttaccct",
}

var iub = [][2]string{
	{"tHa[Nt]", "<4>"}, {"aND|caN|Ha[DS]|WaS", "<3>"}, {"a[NSt]|BY", "<2>"},
	{"<[^>]*>", "|"}, {"\\|[^|][^|]*\\|", "-"},
}

func count(pattern string, seq []byte) int {
	return len(regexp.MustCompile(pattern).FindAllIndex(seq, -1))
}

func replace(pattern, replacement string, seq []byte) []byte {
	return regexp.MustCompile(pattern).ReplaceAllLiteral(seq, []byte(replacement))
}

// task 0: the five replacements, one after the other; task i (1 to 9): variant i - 1.
func task(i int, seq []byte) int {
	if i == 0 {
		s := seq
		for _, r := range iub {
			s = replace(r[0], r[1], s)
		}
		return len(s)
	}
	return count(variants[i-1], seq)
}

func main() {
	input, _ := io.ReadAll(os.Stdin)
	seq := replace(">.*\n|\n", "", input)
	results := make([]int, 10)
	for i := 1; i < 10; i++ {
		results[i] = task(i, seq)
	}
	results[0] = task(0, seq)
	out := bufio.NewWriter(os.Stdout)
	for i, v := range variants {
		fmt.Fprintf(out, "%s %d\n", v, results[i+1])
	}
	fmt.Fprintf(out, "\n%d\n%d\n%d\n", len(input), len(seq), results[0])
	out.Flush()
}
