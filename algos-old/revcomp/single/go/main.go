// reverse-complement, single-threaded, the plain algorithm of the single-thread table (see
// single/README.md): the whole standard input read into memory, each sequence gathered without its
// newlines, then complemented one byte at a time through a 256-entry table, from the end, into an
// output buffer of lines of 60, written with one Write.
package main

import (
	"bytes"
	"io"
	"os"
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

func flush(seq []byte) {
	lines := (len(seq) + LINE - 1) / LINE
	out := make([]byte, len(seq)+lines)
	fill(seq, out, 0, lines)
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
