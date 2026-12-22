// k-nucleotide, eco-single table (SPEC.md, annex A.7), one goroutine: the sequence THREE is read
// from standard input, each letter converted once to a code 0-3. For each length k, the key of
// every k-mer is recomputed at each position by a loop of k (key*4 + code, 64 bits) and counted in
// the standard hash table of the language, a map[uint64]uint32 with its default hashing. Prints the
// frequencies of the 1-mers and 2-mers, then for each of 5 motifs its count and the number of keys
// of its table.
package main

import (
	"bufio"
	"bytes"
	"cmp"
	"fmt"
	"io"
	"os"
	"slices"
)

func code(c byte) byte {
	switch c {
	case 'A', 'a':
		return 0
	case 'C', 'c':
		return 1
	case 'G', 'g':
		return 2
	case 'T', 't':
		return 3
	}
	panic(fmt.Sprintf("not a nucleotide: %q", c))
}

func count(seq []byte, k, first, last int, table map[uint64]uint32) {
	for i := first; i < last; i++ {
		key := uint64(0)
		for _, c := range seq[i : i+k] {
			key = key*4 + uint64(c)
		}
		table[key]++
	}
}

func tableOf(seq []byte, k int) map[uint64]uint32 {
	table := make(map[uint64]uint32)
	count(seq, k, 0, max(len(seq)-k+1, 0), table)
	return table
}

func frequencies(out *bufio.Writer, seq []byte, k int) {
	type entry struct {
		key   uint64
		count uint32
	}
	table := tableOf(seq, k)
	entries := make([]entry, 0, len(table))
	for key, n := range table {
		entries = append(entries, entry{key, n})
	}
	slices.SortFunc(entries, func(a, b entry) int {
		return cmp.Or(cmp.Compare(b.count, a.count), cmp.Compare(a.key, b.key))
	})
	total := float64(max(len(seq)-k+1, 0))
	text := make([]byte, k)
	for _, e := range entries {
		for j := range k {
			text[j] = "ACGT"[(e.key>>(2*(k-1-j)))&3]
		}
		fmt.Fprintf(out, "%s %.3f\n", text, 100*float64(e.count)/total)
	}
	fmt.Fprintln(out)
}

func occurrences(out *bufio.Writer, seq []byte, motif string) {
	table := tableOf(seq, len(motif))
	key := uint64(0)
	for j := range len(motif) {
		key = key*4 + uint64(code(motif[j]))
	}
	fmt.Fprintf(out, "%d\t%s\t%d\n", table[key], motif, len(table))
}

// readSequence returns the lines after the one that starts with ">THREE", up to the next '>'
// line, as codes 0-3.
func readSequence() []byte {
	input, err := io.ReadAll(os.Stdin)
	if err != nil {
		panic(err)
	}
	seq := make([]byte, 0, len(input))
	inside := false
	for line := range bytes.SplitSeq(input, []byte{'\n'}) {
		if len(line) > 0 && line[0] == '>' {
			if inside {
				break
			}
			inside = bytes.HasPrefix(line, []byte(">THREE"))
		} else if inside {
			for _, c := range line {
				seq = append(seq, code(c))
			}
		}
	}
	return seq
}

func main() {
	seq := readSequence()
	out := bufio.NewWriter(os.Stdout)
	frequencies(out, seq, 1)
	frequencies(out, seq, 2)
	for _, motif := range []string{"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"} {
		occurrences(out, seq, motif)
	}
	if err := out.Flush(); err != nil {
		panic(err)
	}
}
