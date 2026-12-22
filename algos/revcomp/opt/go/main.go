// revcomp, opt table (SPEC.md §5.4, annex A.12): a copy of the multi program, as §5.4 allows
// when no family gains 3 %; the trials and their measurements are in JOURNAL.md. Filling and
// writing a sequence while the main thread compacts the next (family 1) took 0.989 × the
// multi's time on the bench machine: the time goes to reading and writing, and three sequences
// leave little to overlap (the same in C# and Tenor, JOURNAL.md). There is no structure to
// lay out, no call to inline and nothing allocated per item. The multi's description follows.
//
// revcomp, multi table (SPEC.md, annex A.12): the single program's algorithm (the whole input read
// into one buffer by io.ReadAll, each sequence compacted in place after its header line, one COMP
// lookup per nucleotide read from the end, each sequence written in one write), with the output of
// each sequence filled by T goroutines (started then awaited with a sync.WaitGroup for each
// sequence), goroutine t taking the contiguous output lines L*t/T to L*(t+1)/T. Reading, splitting
// into lines and writing stay on the main goroutine. T = BENCH_CPU, else the number of logical
// processors.
package main

import (
	"bytes"
	"io"
	"os"
	"runtime"
	"strconv"
	"sync"
)

const LINE = 60

var comp [256]byte

// fill writes the output lines first..last-1 of the reverse complement of seq.
func fill(seq, out []byte, first, last int) {
	n := len(seq)
	for l := first; l < last; l++ {
		end := min(LINE*(l+1), n)
		for i := LINE * l; i < end; i++ {
			out[i+l] = comp[seq[n-1-i]]
		}
		out[end+l] = '\n'
	}
}

// threads is T: BENCH_CPU when it holds a positive integer, else the number of logical processors.
func threads() int {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return t
	}
	return runtime.NumCPU()
}

func write(b []byte) {
	if _, err := os.Stdout.Write(b); err != nil {
		panic(err)
	}
}

func flush(seq []byte, nt int) {
	lines := (len(seq) + LINE - 1) / LINE
	out := make([]byte, len(seq)+lines)
	var wg sync.WaitGroup
	for t := range nt {
		first, last := lines*t/nt, lines*(t+1)/nt
		wg.Go(func() { fill(seq, out, first, last) })
	}
	wg.Wait()
	write(out)
}

func main() {
	nt := threads()
	for i := range comp {
		comp[i] = byte(i)
	}
	from, to := "ACBDGHKMNSRUTWVYacbdghkmnsrutwvy", "TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR"
	for i := range len(from) {
		comp[from[i]] = to[i]
	}
	input, err := io.ReadAll(os.Stdin)
	if err != nil {
		panic(err)
	}
	// The sequence being read, compacted in input[start:end]; start < 0 before the first header.
	start, end := -1, -1
	for pos := 0; pos < len(input); {
		eol := len(input)
		if i := bytes.IndexByte(input[pos:], '\n'); i >= 0 {
			eol = pos + i
		}
		next := min(eol+1, len(input))
		if input[pos] == '>' {
			if start >= 0 {
				flush(input[start:end], nt)
			}
			write(input[pos:next])
			start, end = next, next
		} else if start >= 0 {
			end += copy(input[end:], input[pos:eol])
		}
		pos = next
	}
	if start >= 0 {
		flush(input[start:end], nt)
	}
}
