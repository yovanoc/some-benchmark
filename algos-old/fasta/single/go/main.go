// fasta, single-threaded, the plain algorithm of the single-thread table (see single/README.md): one
// linear congruential generator stepped once per nucleotide, the nucleotide chosen by a linear
// search in the cumulative probabilities, the lines of 60 written one by one through a
// bufio.Writer of the standard library (default size).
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

func random(out *bufio.Writer, header string, symbols string, probabilities []float64, count int) {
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
		for i := 0; i < n; i++ {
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
