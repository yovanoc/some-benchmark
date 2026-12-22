// k-nucleotide, optimized table (see SPEC.md, section 5.4): the plain algorithm of the single-thread table
// (single/README.md) on goroutines with a free split. The positions of each of the 7 tasks
// (2 frequency tables, 5 motifs) are cut into BENCH_CPU blocks, each counted into its own table;
// all 7 x BENCH_CPU blocks are taken one by one from an atomic counter, the largest k first. Then
// the 7 tasks are taken one by one, the largest k first: each adds its block tables into a
// complete table and writes its lines into its own buffer, printed in order.
// The hash table is the one single/README.md imposes, written here: open addressing, uint64 keys and uint32 counts in
// two arrays, power-of-two capacity (1024 at first), multiplicative hash, linear probing, doubled
// when more than half full.
package main

import (
	"bytes"
	"fmt"
	"io"
	"os"
	"runtime"
	"sort"
	"strconv"
	"sync"
	"sync/atomic"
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

func frequencies(out *bytes.Buffer, t *table, length, k int) {
	type entry struct {
		key   uint64
		count uint32
	}
	var entries []entry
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
	total := float64(length - k + 1)
	for _, e := range entries {
		text := make([]byte, k)
		for j := 0; j < k; j++ {
			text[j] = "ACGT"[(e.key>>(2*(k-1-j)))&3]
		}
		fmt.Fprintf(out, "%s %.3f\n", text, 100*float64(e.count)/total)
	}
	fmt.Fprintln(out)
}

func occurrences(out *bytes.Buffer, table *table, motif string) {
	key := uint64(0)
	for j := 0; j < len(motif); j++ {
		key = key*4 + code(motif[j])
	}
	fmt.Fprintf(out, "%d\t%s\n", table.get(key), motif)
}

// The 7 tasks in output order, with their length k; taken from the largest k down.
var (
	motifs = []string{"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"}
	taskK  = []int{1, 2, 3, 4, 6, 12, 18}
)

func threads() int {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return t
	}
	return runtime.NumCPU()
}

// runAll starts n goroutines running f and waits for them.
func runAll(n int, f func()) {
	var wg sync.WaitGroup
	for range n {
		wg.Add(1)
		go func() {
			defer wg.Done()
			f()
		}()
	}
	wg.Wait()
}

func run(seq []byte) []bytes.Buffer {
	nt := threads()
	blocks := make([]*table, 7*nt) // blocks[task*nt+b]
	var next atomic.Int64
	runAll(nt, func() {
		for n := int(next.Add(1) - 1); n < 7*nt; n = int(next.Add(1) - 1) {
			task, b := 6-n/nt, n%nt
			k := taskK[task]
			positions := max(len(seq)-k+1, 0)
			blocks[task*nt+b] = newTable(10)
			count(seq, k, positions*b/nt, positions*(b+1)/nt, blocks[task*nt+b])
		}
	})
	texts := make([]bytes.Buffer, 7)
	next.Store(0)
	runAll(min(nt, 7), func() {
		for n := int(next.Add(1) - 1); n < 7; n = int(next.Add(1) - 1) {
			task := 6 - n
			t := blocks[task*nt]
			for _, other := range blocks[task*nt+1 : (task+1)*nt] {
				for j, c := range other.counts {
					if c != 0 {
						t.add(other.keys[j], c)
					}
				}
			}
			if task < 2 {
				frequencies(&texts[task], t, len(seq), taskK[task])
			} else {
				occurrences(&texts[task], t, motifs[task-2])
			}
		}
	})
	return texts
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
	for _, text := range run(seq) {
		os.Stdout.Write(text.Bytes())
	}
}
