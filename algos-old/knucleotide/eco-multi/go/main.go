// k-nucleotide, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the single-thread algorithm, whose count of each length k is split into
// BENCH_CPU contiguous runs of positions, one thread per run (created then joined for every k),
// each counting into its own hash table; the main thread then adds the tables together.
// (map[uint64]uint32).
package main

import (
	"bufio"
	"bytes"
	"fmt"
	"io"
	"os"
	"runtime"
	"sort"
	"strconv"
	"sync"
)

func code(c byte) uint64 {
	switch c {
	case 'A':
		return 0
	case 'C':
		return 1
	case 'G':
		return 2
	}
	return 3
}

func count(seq []byte, k, first, last int, table map[uint64]uint32) {
	for i := first; i < last; i++ {
		key := uint64(0)
		for j := 0; j < k; j++ {
			key = key*4 + code(seq[i+j])
		}
		table[key]++
	}
}

func threads() int {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return t
	}
	return runtime.NumCPU()
}

func tableOf(seq []byte, k int) map[uint64]uint32 {
	positions := max(len(seq)-k+1, 0)
	nt := threads()
	tables := make([]map[uint64]uint32, nt)
	var wg sync.WaitGroup
	for t := 0; t < nt; t++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			tables[t] = make(map[uint64]uint32)
			count(seq, k, positions*t/nt, positions*(t+1)/nt, tables[t])
		}()
	}
	wg.Wait()
	for _, other := range tables[1:] {
		for key, n := range other {
			tables[0][key] += n
		}
	}
	return tables[0]
}

func frequencies(out *bufio.Writer, seq []byte, k int) {
	type entry struct {
		key   uint64
		count uint32
	}
	var entries []entry
	for key, n := range tableOf(seq, k) {
		entries = append(entries, entry{key, n})
	}
	sort.Slice(entries, func(a, b int) bool {
		if entries[a].count != entries[b].count {
			return entries[a].count > entries[b].count
		}
		return entries[a].key < entries[b].key
	})
	total := float64(len(seq) - k + 1)
	for _, e := range entries {
		text := make([]byte, k)
		for j := 0; j < k; j++ {
			text[j] = "ACGT"[(e.key>>(2*(k-1-j)))&3]
		}
		fmt.Fprintf(out, "%s %.3f\n", text, 100*float64(e.count)/total)
	}
	fmt.Fprintln(out)
}

func occurrences(out *bufio.Writer, seq []byte, motif string) {
	table := tableOf(seq, len(motif))
	key := uint64(0)
	for j := 0; j < len(motif); j++ {
		key = key*4 + code(motif[j])
	}
	fmt.Fprintf(out, "%d\t%s\n", table[key], motif)
}

func main() {
	input, _ := io.ReadAll(os.Stdin)
	seq := make([]byte, 0, len(input))
	inside := false
	for _, line := range bytes.Split(input, []byte{'\n'}) {
		if len(line) > 0 && line[0] == '>' {
			if inside {
				break
			}
			inside = bytes.HasPrefix(line, []byte(">THREE"))
		} else if inside {
			seq = append(seq, bytes.ToUpper(line)...)
		}
	}
	out := bufio.NewWriter(os.Stdout)
	frequencies(out, seq, 1)
	frequencies(out, seq, 2)
	for _, motif := range []string{"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"} {
		occurrences(out, seq, motif)
	}
	out.Flush()
}
