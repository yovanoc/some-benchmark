// reverse-complement, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table,
// the single-thread algorithm, whose complement of each sequence is split into BENCH_CPU contiguous
// runs of output lines, one thread per run, created then joined for every sequence; reading,
// gathering and writing stay on the main thread. Three sequences and a run dominated by input and
// output: a pool gains nothing here, the program is the one of the multi-thread table.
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

func fill(seq []byte, out []byte, first, last int) {
	n := len(seq)
	for l := first; l < last; l++ {
		end := min((l+1)*LINE, n)
		for i := l * LINE; i < end; i++ {
			out[i+l] = comp[seq[n-1-i]]
		}
		out[end+l] = '\n'
	}
}

func threads() int {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return t
	}
	return runtime.NumCPU()
}

func flush(seq []byte) {
	lines := (len(seq) + LINE - 1) / LINE
	out := make([]byte, len(seq)+lines)
	nt := threads()
	var wg sync.WaitGroup
	for t := 0; t < nt; t++ {
		first, last := lines*t/nt, lines*(t+1)/nt
		wg.Add(1)
		go func() {
			defer wg.Done()
			fill(seq, out, first, last)
		}()
	}
	wg.Wait()
	os.Stdout.Write(out)
}

func main() {
	for i := range comp {
		comp[i] = byte(i)
	}
	from, to := "ACBDGHKMNSRUTWVYacbdghkmnsrutwvy", "TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR"
	for i := 0; i < len(from); i++ {
		comp[from[i]] = to[i]
	}
	input, _ := io.ReadAll(os.Stdin)
	seq := make([]byte, 0, len(input))
	started := false
	for pos := 0; pos < len(input); {
		end := bytes.IndexByte(input[pos:], '\n')
		if end < 0 {
			end = len(input)
		} else {
			end += pos
		}
		line := input[pos:end]
		if len(line) > 0 && line[0] == '>' {
			if started {
				flush(seq)
			}
			started = true
			seq = seq[:0]
			os.Stdout.Write(input[pos:min(end+1, len(input))])
		} else {
			seq = append(seq, line...)
		}
		pos = end + 1
	}
	if started {
		flush(seq)
	}
}
