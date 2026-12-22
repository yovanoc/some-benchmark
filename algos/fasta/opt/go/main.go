// fasta, opt table (SPEC.md §5.4, annex A.4): the single program's algorithm and output (one
// generator stepped once per nucleotide in output order, a linear search in the cumulative
// probabilities), with goroutines in a free split (family 1). The random sequences go by blocks of
// 16384 lines of 60, in a pipeline whose three stages run at once: one goroutine draws block k+1,
// the main goroutine writes block k-1 in one Write through the bufio.Writer of the default size, and
// every goroutine that is free chooses the nucleotides of block k, taking the next run of 256 lines
// from an atomic counter. The generator, sequential, sets the pace; in the multi program the search
// and the write wait for it, here they run beside it. At most BENCH_CPU goroutines, started then
// awaited with a sync.WaitGroup for each block; with one, the stages run in turn on the main
// goroutine. The ALU repeat stays on the main goroutine, line by line. No other family applies in
// Go: it can only forbid inlining (family 4), and the alphabet as an array of structs (family 3)
// was 8 % slower in Go (JOURNAL.md).
package main

import (
	"bufio"
	"os"
	"runtime"
	"strconv"
	"sync"
	"sync/atomic"
)

const (
	IM        = 139968
	IA        = 3877
	IC        = 29573
	LINE      = 60
	BLOCK     = 16384 * LINE
	RUN_LINES = 256
)

const ALU = "GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGG" +
	"GAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGA" +
	"CCAGCCTGGCCAACATGGTGAAACCCCGTCTCTACTAAAAAT" +
	"ACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCA" +
	"GCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAACCCGGG" +
	"AGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCC" +
	"AGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA"

var seed uint32 = 42

func randomNext() float64 {
	seed = (seed*IA + IC) % IM
	return float64(seed) / IM
}

func repeat(out *bufio.Writer, header string, count int) {
	out.WriteString(header)
	var line [LINE + 1]byte
	pos := 0
	for count > 0 {
		n := min(count, LINE)
		for i := range n {
			line[i] = ALU[pos]
			if pos+1 == len(ALU) {
				pos = 0
			} else {
				pos++
			}
		}
		line[n] = '\n'
		out.Write(line[:n+1])
		count -= n
	}
}

func threads() int {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return t
	}
	return runtime.NumCPU()
}

func draw(r []float64) {
	for i := range r {
		r[i] = randomNext()
	}
}

// The nucleotides of the lines first to last of a block of m draws r: line l at byte 61*l of text.
func lines(r []float64, text []byte, cumulative []float64, symbols string, m, first, last int) {
	k := len(symbols)
	for l := first; l < last; l++ {
		values := r[l*LINE : min((l+1)*LINE, m)]
		line := text[l*(LINE+1) : l*(LINE+1)+len(values)+1]
		for i, x := range values {
			j := 0
			for j < k-1 && x >= cumulative[j] {
				j++
			}
			line[i] = symbols[j]
		}
		line[len(values)] = '\n'
	}
}

// Block k: its m draws r and its text of nl lines of 61 bytes, cut into runs of RUN_LINES lines
// that the goroutines take one by one.
type block struct {
	r          []float64
	text       []byte
	cumulative []float64
	symbols    string
	m, nl      int
	runs       int64
	taken      atomic.Int64
}

func (b *block) search() {
	for run := b.taken.Add(1) - 1; run < b.runs; run = b.taken.Add(1) - 1 {
		first := int(run) * RUN_LINES
		lines(b.r, b.text, b.cumulative, b.symbols, b.m, first, min(first+RUN_LINES, b.nl))
	}
}

func random(out *bufio.Writer, nt int, header, symbols string, probabilities []float64, count int) {
	cumulative := make([]float64, len(probabilities))
	sum := 0.0
	for i, p := range probabilities {
		sum += p
		cumulative[i] = sum
	}
	out.WriteString(header)
	size := min(count, BLOCK)
	r, rNext := make([]float64, size), make([]float64, size)
	text, textPrev := make([]byte, size+(size+LINE-1)/LINE), make([]byte, size+(size+LINE-1)/LINE)
	prev := 0
	draw(r)
	for start := 0; start < count; {
		m := min(count-start, BLOCK)
		nl := (m + LINE - 1) / LINE
		b := &block{r: r, text: text, cumulative: cumulative, symbols: symbols, m: m, nl: nl,
			runs: int64((nl + RUN_LINES - 1) / RUN_LINES)}
		ahead := rNext[:min(count-start-m, BLOCK)]
		var wg sync.WaitGroup
		if nt > 1 {
			wg.Go(func() {
				draw(ahead)
				b.search()
			})
			for range nt - 2 {
				wg.Go(b.search)
			}
		} else {
			draw(ahead)
		}
		out.Write(textPrev[:prev])
		b.search()
		wg.Wait()
		r, rNext = rNext, r
		text, textPrev = textPrev, text
		prev = m + nl
		start += m
	}
	out.Write(textPrev[:prev])
}

func main() {
	n := 1000
	if len(os.Args) > 1 {
		if v, err := strconv.Atoi(os.Args[1]); err == nil {
			n = v
		}
	}
	nt := threads()
	out := bufio.NewWriter(os.Stdout)
	repeat(out, ">ONE Homo sapiens alu\n", n*2)
	random(out, nt, ">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY",
		[]float64{0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02}, n*3)
	random(out, nt, ">THREE Homo sapiens frequency\n", "acgt",
		[]float64{0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008}, n*5)
	// bufio.Writer keeps the first write error and returns it here.
	if err := out.Flush(); err != nil {
		panic(err)
	}
}
