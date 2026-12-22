// regexredux, écosystème, eco-single (SPEC.md, annex A.11), with Go's regexp package (default
// options), each pattern compiled where it is used: the whole standard input is read, the headers
// and newlines removed (">.*\n|\n" replaced by nothing), then the ten tasks run one after the
// other on that sequence: tasks 1 to 9 count the non-overlapping matches of the nine variants,
// task 0 applies the five IUB replacements one after the other and keeps the final length. One
// thread.
package main

import (
	"bufio"
	"fmt"
	"io"
	"os"
	"regexp"
)

var variants = [9]string{
	"agggtaaa|tttaccct", "[cgt]gggtaaa|tttaccc[acg]", "a[act]ggtaaa|tttacc[agt]t",
	"ag[act]gtaaa|tttac[agt]ct", "agg[act]taaa|ttta[agt]cct", "aggg[acg]aaa|ttt[cgt]ccct",
	"agggt[cgt]aa|tt[acg]accct", "agggta[cgt]a|t[acg]taccct", "agggtaa[cgt]|[acg]ttaccct",
}

var iub = [5][2]string{
	{"tHa[Nt]", "<4>"}, {"aND|caN|Ha[DS]|WaS", "<3>"}, {"a[NSt]|BY", "<2>"},
	{"<[^>]*>", "|"}, {`\|[^|][^|]*\|`, "-"},
}

func count(pattern string, seq []byte) int {
	return len(regexp.MustCompile(pattern).FindAllIndex(seq, -1))
}

func replace(pattern, replacement string, seq []byte) []byte {
	return regexp.MustCompile(pattern).ReplaceAllLiteral(seq, []byte(replacement))
}

// task 0: the length after the five IUB replacements; task i (1 to 9): the matches of variant i - 1.
func task(i int, seq []byte) int {
	if i > 0 {
		return count(variants[i-1], seq)
	}
	s := seq
	for _, r := range iub {
		s = replace(r[0], r[1], s)
	}
	return len(s)
}

func main() {
	input, err := io.ReadAll(os.Stdin)
	if err != nil {
		panic(err)
	}
	seq := replace(">.*\n|\n", "", input)
	var results [10]int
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
