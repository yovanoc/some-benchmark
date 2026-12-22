// k-nucleotide, opt table (SPEC.md §5.4, annex A.7): a copy of the multi program, as §5.4
// allows when no family gains 3 %; the trials and their measurements are in JOURNAL.md. The
// 7 tables cut into blocks of positions taken one by one from an atomic counter, largest k
// first, each table summed by the thread that counted its last block (family 1), took 0.990
// × the multi's time on the bench machine. The table already holds its keys and counts in
// arrays of integers, unboxed (families 3 and 6); Go can only forbid inlining (family 4)
// and has no aliasing annotation (family 5); sync.Pool (family 7) would hand back tables that
// must be cleared like new ones. The multi's description follows.
//
// k-nucleotide, multi table (SPEC.md, annex A.7): the algorithm of the single table, whose count of
// each length k is split into T = BENCH_CPU contiguous blocks of positions, one goroutine per block
// (started then waited for with a sync.WaitGroup for every k), each counting into its own table;
// the main goroutine then adds the occupied slots of tables 1..T-1, in slot order, into table 0.
// The sequence THREE is read from standard input, each letter converted once to a code 0-3; the
// key of every k-mer is recomputed at each position by a loop of k (key*4 + code, 64 bits). The
// hash table is the one the annex imposes, written here: open addressing, uint64 keys and uint32
// counts in two arrays, capacity 1024 at first, multiplicative hash, linear probing, doubled when
// more than half full. Prints the frequencies of the 1-mers and 2-mers, then for each of 5 motifs
// its count and the number of keys of its table.
package main

import (
	"bufio"
	"bytes"
	"cmp"
	"fmt"
	"io"
	"os"
	"runtime"
	"slices"
	"strconv"
	"sync"
)

// table is the hash table of the annex. A slot is empty when its count is 0: every key held has
// been counted at least once.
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
	if t.size*2 > mask+1 {
		// more than half full: double, reinsert every entry in slot order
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

func count(seq []byte, k, first, last int, t *table) {
	for i := first; i < last; i++ {
		key := uint64(0)
		for _, c := range seq[i : i+k] {
			key = key*4 + uint64(c)
		}
		t.add(key, 1)
	}
}

func threads() int {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return t
	}
	return runtime.NumCPU()
}

func tableOf(seq []byte, k, nt int) *table {
	positions := max(len(seq)-k+1, 0)
	tables := make([]*table, nt)
	var wg sync.WaitGroup
	for t := range nt {
		wg.Go(func() {
			tables[t] = newTable(10)
			count(seq, k, positions*t/nt, positions*(t+1)/nt, tables[t])
		})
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

func frequencies(out *bufio.Writer, seq []byte, k, nt int) {
	type entry struct {
		key   uint64
		count uint32
	}
	t := tableOf(seq, k, nt)
	entries := make([]entry, 0, t.size)
	for j, n := range t.counts {
		if n != 0 {
			entries = append(entries, entry{t.keys[j], n})
		}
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

func occurrences(out *bufio.Writer, seq []byte, motif string, nt int) {
	t := tableOf(seq, len(motif), nt)
	key := uint64(0)
	for j := range len(motif) {
		key = key*4 + uint64(code(motif[j]))
	}
	fmt.Fprintf(out, "%d\t%s\t%d\n", t.get(key), motif, t.size)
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
	nt := threads()
	seq := readSequence()
	out := bufio.NewWriter(os.Stdout)
	frequencies(out, seq, 1, nt)
	frequencies(out, seq, 2, nt)
	for _, motif := range []string{"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"} {
		occurrences(out, seq, motif, nt)
	}
	if err := out.Flush(); err != nil {
		panic(err)
	}
}
