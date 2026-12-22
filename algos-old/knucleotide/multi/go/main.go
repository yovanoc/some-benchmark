// k-nucleotide, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the single-thread algorithm, whose count of each length k is split into
// BENCH_CPU contiguous runs of positions, one thread per run (created then joined for every k),
// each counting into its own hash table; the main thread then adds the tables together.
// The hash table is the one single/README.md imposes, written here: open addressing, uint64
// keys and uint32 counts in two arrays, power-of-two capacity (1024 at first), multiplicative
// hash, linear probing, doubled when more than half full.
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

// table is the hash table single/README.md imposes. A slot is empty when its count is 0: every
// key held has been counted at least once.
type table struct {
	keys   []uint64
	counts []uint32
	bits   uint
	size   int
}

func newTable(bits uint) *table {
	return &table{keys: make([]uint64, 1<<bits), counts: make([]uint32, 1<<bits), bits: bits}
}

func (t *table) slot(key uint64) int {
	return int((key * 0x9E3779B97F4A7C15) >> (64 - t.bits))
}

func (t *table) add(key uint64, n uint32) {
	mask := len(t.counts) - 1
	i := t.slot(key)
	for t.counts[i] != 0 {
		if t.keys[i] == key {
			t.counts[i] += n
			return
		}
		i = (i + 1) & mask
	}
	t.keys[i] = key
	t.counts[i] = n
	t.size++
	if t.size*2 > mask+1 { // more than half full: double, reinsert every entry
		old := *t
		*t = *newTable(old.bits + 1)
		for j, c := range old.counts {
			if c != 0 {
				t.add(old.keys[j], c)
			}
		}
	}
}

func (t *table) get(key uint64) uint32 {
	mask := len(t.counts) - 1
	for i := t.slot(key); t.counts[i] != 0; i = (i + 1) & mask {
		if t.keys[i] == key {
			return t.counts[i]
		}
	}
	return 0
}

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

func count(seq []byte, k, first, last int, table *table) {
	for i := first; i < last; i++ {
		key := uint64(0)
		for j := 0; j < k; j++ {
			key = key*4 + code(seq[i+j])
		}
		table.add(key, 1)
	}
}

func threads() int {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return t
	}
	return runtime.NumCPU()
}

func tableOf(seq []byte, k int) *table {
	positions := max(len(seq)-k+1, 0)
	nt := threads()
	tables := make([]*table, nt)
	var wg sync.WaitGroup
	for t := 0; t < nt; t++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			tables[t] = newTable(10)
			count(seq, k, positions*t/nt, positions*(t+1)/nt, tables[t])
		}()
	}
	wg.Wait()
	for _, other := range tables[1:] {
		for j, n := range other.counts {
			if n != 0 {
				tables[0].add(other.keys[j], n)
			}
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
	t := tableOf(seq, k)
	for j, n := range t.counts {
		if n != 0 {
			entries = append(entries, entry{t.keys[j], n})
		}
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
	fmt.Fprintf(out, "%d\t%s\n", table.get(key), motif)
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
