// revcomp, single table (SPEC.md, annex A.12), on one goroutine. The whole standard input is read
// into one buffer (io.ReadAll), then taken line by line. A header line is written as is; the lines
// of a sequence are compacted in place in that buffer, end to end without their newlines, right
// after their header line. At the next header and at the end, the sequence is complemented through
// the 256-entry COMP table, one lookup per nucleotide read from its end, into an output buffer of
// lines of 60, written in one write.
package main

import (
	"bytes"
	"io"
	"os"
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

func write(b []byte) {
	if _, err := os.Stdout.Write(b); err != nil {
		panic(err)
	}
}

func flush(seq []byte) {
	lines := (len(seq) + LINE - 1) / LINE
	out := make([]byte, len(seq)+lines)
	fill(seq, out, 0, lines)
	write(out)
}

func main() {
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
				flush(input[start:end])
			}
			write(input[pos:next])
			start, end = next, next
		} else if start >= 0 {
			end += copy(input[end:], input[pos:eol])
		}
		pos = next
	}
	if start >= 0 {
		flush(input[start:end])
	}
}
