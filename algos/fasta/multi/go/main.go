// fasta, multi table (SPEC.md, annex A.4): the single program's algorithm, with the random
// sequences in blocks of B = 16384 lines of 60. For each block the main goroutine steps the one
// generator once per nucleotide, in order; then T goroutines (BENCH_CPU, started then awaited with
// a sync.WaitGroup for each block) each choose the nucleotides of a contiguous run of lines, L*t/T
// to L*(t+1)/T, by the single's linear search into the block buffer; then the main goroutine writes
// the block in one Write through the bufio.Writer of the default size. The ALU repeat stays on the
// main goroutine, line by line.
package main

import (
	"bufio"
	"os"
	"runtime"
	"strconv"
	"sync"
)

const (
	IM          = 139968
	IA          = 3877
	IC          = 29573
	LINE        = 60
	BLOCK_LINES = 16384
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

func random(out *bufio.Writer, nt int, header, symbols string, probabilities []float64, count int) {
	cumulative := make([]float64, len(probabilities))
	sum := 0.0
	for i, p := range probabilities {
		sum += p
		cumulative[i] = sum
	}
	out.WriteString(header)
	r := make([]float64, BLOCK_LINES*LINE)
	block := make([]byte, BLOCK_LINES*(LINE+1))
	for count > 0 {
		m := min(count, BLOCK_LINES*LINE)
		nl := (m + LINE - 1) / LINE
		for i := range m {
			r[i] = randomNext()
		}
		var wg sync.WaitGroup
		for t := range nt {
			first, last := nl*t/nt, nl*(t+1)/nt
			wg.Go(func() { lines(r, block, cumulative, symbols, m, first, last) })
		}
		wg.Wait()
		out.Write(block[:m+nl])
		count -= m
	}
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
