// fasta, single table (SPEC.md, annex A.4): the ALU sequence repeated over 2n nucleotides, then 3n
// and 5n nucleotides drawn from the IUB and HOMO probabilities. One linear congruential generator
// (seed 42), stepped once per nucleotide in output order and divided by IM in float64; the
// nucleotide is the first symbol whose cumulative probability exceeds the draw, found by a linear
// search. Lines of 60, each written in one Write through a bufio.Writer of the default size, on one
// goroutine.
package main

import (
	"bufio"
	"os"
	"strconv"
)

const (
	IM   = 139968
	IA   = 3877
	IC   = 29573
	LINE = 60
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

func random(out *bufio.Writer, header, symbols string, probabilities []float64, count int) {
	cumulative := make([]float64, len(probabilities))
	sum := 0.0
	for i, p := range probabilities {
		sum += p
		cumulative[i] = sum
	}
	out.WriteString(header)
	k := len(symbols)
	var line [LINE + 1]byte
	for count > 0 {
		n := min(count, LINE)
		for i := range n {
			r := randomNext()
			j := 0
			for j < k-1 && r >= cumulative[j] {
				j++
			}
			line[i] = symbols[j]
		}
		line[n] = '\n'
		out.Write(line[:n+1])
		count -= n
	}
}

func main() {
	n := 1000
	if len(os.Args) > 1 {
		if v, err := strconv.Atoi(os.Args[1]); err == nil {
			n = v
		}
	}
	out := bufio.NewWriter(os.Stdout)
	repeat(out, ">ONE Homo sapiens alu\n", n*2)
	random(out, ">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY",
		[]float64{0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02}, n*3)
	random(out, ">THREE Homo sapiens frequency\n", "acgt",
		[]float64{0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008}, n*5)
	// bufio.Writer keeps the first write error and returns it here.
	if err := out.Flush(); err != nil {
		panic(err)
	}
}
