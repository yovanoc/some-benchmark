// fasta, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table, the
// single-thread algorithm by blocks of 1024 lines; for each block the main goroutine steps the
// linear congruential generator once per nucleotide, BENCH_CPU goroutines (contiguous runs of
// lines; the Go runtime runs them on its pool of threads) choose the nucleotides by the linear
// search of the single program, then the main goroutine writes the block. Go has no compile-time
// evaluation of tables: the program is the one of the multi-thread table.
package main

import (
	"bufio"
	"os"
	"runtime"
	"strconv"
	"sync"
)

const (
	IM   = 139968
	IA   = 3877
	IC   = 29573
	LINE = 60
	BLOCK_LINES = 1024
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
		for i := 0; i < n; i++ {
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

func lines(r []float64, out []byte, cumulative []float64, symbols string, m, first, last int) {
	k := len(symbols)
	for l := first; l < last; l++ {
		start := l * LINE
		n := min(m-start, LINE)
		line := out[l*(LINE+1):]
		for i := 0; i < n; i++ {
			x := r[start+i]
			j := 0
			for j < k-1 && x >= cumulative[j] {
				j++
			}
			line[i] = symbols[j]
		}
		line[n] = '\n'
	}
}

func random(out *bufio.Writer, header string, symbols string, probabilities []float64, count int) {
	cumulative := make([]float64, len(probabilities))
	sum := 0.0
	for i, p := range probabilities {
		sum += p
		cumulative[i] = sum
	}
	out.WriteString(header)
	nt := threads()
	r := make([]float64, BLOCK_LINES*LINE)
	block := make([]byte, BLOCK_LINES*(LINE+1))
	for count > 0 {
		m := min(count, BLOCK_LINES*LINE)
		nl := (m + LINE - 1) / LINE
		for i := 0; i < m; i++ {
			r[i] = randomNext()
		}
		var wg sync.WaitGroup
		for t := 0; t < nt; t++ {
			first, last := nl*t/nt, nl*(t+1)/nt
			wg.Add(1)
			go func() {
				defer wg.Done()
				lines(r, block, cumulative, symbols, m, first, last)
			}()
		}
		wg.Wait()
		out.Write(block[:m+nl])
		count -= m
	}
}

func main() {
	n := 1000
	if len(os.Args) > 1 {
		n, _ = strconv.Atoi(os.Args[1])
	}
	out := bufio.NewWriter(os.Stdout)
	repeat(out, ">ONE Homo sapiens alu\n", n*2)
	random(out, ">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY",
		[]float64{0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02}, n*3)
	random(out, ">THREE Homo sapiens frequency\n", "acgt",
		[]float64{0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008}, n*5)
	out.Flush()
}
