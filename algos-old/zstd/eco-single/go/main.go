// Reference of examples/algos/zstd in Go: the same corpora and work as eco-single/c/main.c, with
// github.com/klauspost/compress/zstd, the Zstandard library of the Go ecosystem (pure Go): one
// encoder per level (its levels 1 and 3: EncoderLevelFromZstd), one decoder, both reused, with their
// default options (checksum and content size in the frame) and a concurrency of 1 (one thread).
// The corpora are generated in Go. Arguments: corpus size in MiB (default 8), number of timed runs
// (default 10). Standard output: corpus checksums and round trip checks; standard error: sizes,
// ratios and best throughputs (MB = 10^6 bytes).
package main

import (
	"bytes"
	"fmt"
	"math"
	"os"
	"strconv"
	"time"
	"unsafe"

	"github.com/klauspost/compress/zstd"
)

var state uint64 = 0x9E3779B97F4A7C15

func next() uint64 {
	state = state*6364136223846793005 + 1442695040888963407
	return state >> 33
}

var words = []string{"the", "of", "and", "to", "in", "a", "is", "that", "for", "it", "as", "was", "with", "be", "by",
	"on", "not", "he", "this", "are", "or", "his", "from", "at", "which", "but", "have", "an", "had", "they", "you", "were",
	"their", "one", "all", "we", "can", "her", "has", "there", "been", "if", "more", "when", "will", "would", "who", "so", "no",
	"compression", "stream", "window", "literal", "sequence", "offset", "entropy", "table", "state", "decoder", "encoder",
	"frame", "block", "Huffman", "checksum"}

var tags = []string{"alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota", "kappa", "lambda",
	"mu", "nu", "xi", "omicron", "pi"}

func text(size uint64) []byte {
	out := make([]byte, size)
	var p, column, left uint64
	capital := true
	digits := make([]byte, 0, 12)
	for p < size {
		if left == 0 {
			left = 4 + next()%16
			capital = true
		}
		r := next()
		w := words[((r&63)*((r>>6)&63))>>6]
		if (r>>12)%16 == 0 {
			digits = strconv.AppendUint(digits[:0], (r>>16)%100000, 10)
			w = unsafe.String(&digits[0], len(digits))
		}
		n := uint64(len(w))
		for i := uint64(0); i < n && p < size; i++ {
			c := w[i]
			if i == 0 && capital && c >= 97 {
				c -= 32
			}
			out[p] = c
			p++
		}
		capital = false
		column += n
		left--
		if left == 0 && p < size {
			out[p] = 46
			p++
			column++
		}
		if p < size {
			if column >= 72 {
				out[p] = 10
				column = 0
			} else {
				out[p] = 32
				column++
			}
			p++
		}
	}
	return out
}

func put(b []byte, p, v, n uint64) {
	for i := uint64(0); i < n; i++ {
		b[p+i] = byte(v >> (8 * i))
	}
}

func binaryCorpus(size uint64) []byte {
	out := make([]byte, size)
	var clock, value uint64 = 1700000000, 1 << 31
	for i := uint64(0); i < size/32; i++ {
		p := i * 32
		r := next()
		clock += r % 1000
		value = value + (r>>10)%201 - 100
		put(out, p, i, 4)
		put(out, p+4, clock, 4)
		put(out, p+8, value, 4)
		put(out, p+12, ((r>>18)%8)*257, 2)
		put(out, p+14, uint64(1)<<((r>>21)%4), 2)
		tag := tags[(r>>23)%16]
		for k := 0; k < len(tag) && k < 8; k++ {
			out[p+16+uint64(k)] = tag[k]
		}
		if (r>>27)%2 == 0 {
			put(out, p+24, next(), 4)
			put(out, p+28, next(), 4)
		}
	}
	return out
}

func fnv(b []byte) uint64 {
	h := uint64(0xCBF29CE484222325)
	for _, c := range b {
		h = (h ^ uint64(c)) * 0x100000001B3
	}
	return h
}

var start = time.Now()

func now() uint64 {
	return uint64(time.Since(start))
}

func run(name string, data []byte, runs uint64) {
	size := uint64(len(data))
	fmt.Printf("%s: %d bytes, fnv %016x\n", name, size, fnv(data))
	back := make([]byte, size)
	d, err := zstd.NewReader(nil, zstd.WithDecoderConcurrency(1))
	if err != nil {
		panic(err)
	}
	defer d.Close()
	for level := 1; level <= 3; level += 2 {
		c, err := zstd.NewWriter(nil, zstd.WithEncoderLevel(zstd.EncoderLevelFromZstd(level)), zstd.WithEncoderConcurrency(1))
		if err != nil {
			panic(err)
		}
		z := c.EncodeAll(data, nil)
		bestC, bestD := uint64(math.MaxUint64), uint64(math.MaxUint64)
		for k := uint64(0); k < runs; k++ {
			t0 := now()
			z = c.EncodeAll(data, z[:0])
			bestC = min(bestC, now()-t0)
		}
		out, err := d.DecodeAll(z, back[:0])
		for k := uint64(0); k < runs && err == nil; k++ {
			t0 := now()
			out, err = d.DecodeAll(z, back[:0])
			bestD = min(bestD, now()-t0)
		}
		check := "FAILED"
		if err == nil && bytes.Equal(out, data) {
			check = "ok"
		}
		fmt.Printf("  level %d: round trip %s\n", level, check)
		fmt.Fprintf(os.Stderr, "go %s level %d: %d -> %d bytes, ratio %.3f, compress %.1f MB/s, decompress %.1f MB/s\n", name, level,
			size, len(z), float64(size)/float64(len(z)), float64(size)*1000.0/float64(bestC),
			float64(size)*1000.0/float64(bestD))
		c.Close()
	}
}

func argument(i int, fallback uint64) uint64 {
	if len(os.Args) > i {
		if v, err := strconv.ParseUint(os.Args[i], 10, 64); err == nil {
			return v
		}
	}
	return fallback
}

func main() {
	size := argument(1, 8) * 1048576
	runs := argument(2, 10)
	run("text", text(size), runs)
	run("binary", binaryCorpus(size), runs)
}
