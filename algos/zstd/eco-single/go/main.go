// zstd, écosystème eco-single (SPEC.md, annexe A.16), with github.com/klauspost/compress/zstd, the
// Zstandard library of the Go ecosystem (in Go), and its EncodeAll / DecodeAll API. One 64-bit LCG
// generates a text corpus (words and numbers, sentences, lines of about 72 columns), then a binary
// corpus (32-byte records), of m MiB each. For each corpus: its FNV-1a hash, then for level 1 and
// level 3 an Encoder (EncoderLevelFromZstd of the level with its default parameters, CRC on, content
// size by default; concurrency 1: one thread) compresses it once, then r times (timed), each time into
// a frame of its own, kept; the corpus's Decoder (concurrency 1), reused, decompresses the first
// frame, then the r others (timed), into one preallocated buffer, compared with the corpus after each
// decompression. The round trip is ok if every output equals the corpus and every frame descriptor
// declares the checksum and the content size. Arguments: m and r. Standard output: hashes and round
// trip checks; standard error: module version, sizes, ratios and best throughputs (MB = 10^6 bytes).
package main

import (
	"bytes"
	"fmt"
	"math"
	"os"
	"runtime/debug"
	"strconv"
	"time"

	"github.com/klauspost/compress/zstd"
)

var state uint64 = 0x9E3779B97F4A7C15

// next returns the next 31 random bits (64-bit LCG of Knuth's MMIX, high bits).
func next() uint64 {
	state = state*6364136223846793005 + 1442695040888963407
	return state >> 33
}

var words = [64]string{"the", "of", "and", "to", "in", "a", "is", "that", "for", "it", "as", "was", "with", "be", "by",
	"on", "not", "he", "this", "are", "or", "his", "from", "at", "which", "but", "have", "an", "had", "they", "you", "were",
	"their", "one", "all", "we", "can", "her", "has", "there", "been", "if", "more", "when", "will", "would", "who", "so",
	"no", "compression", "stream", "window", "literal", "sequence", "offset", "entropy", "table", "state", "decoder",
	"encoder", "frame", "block", "Huffman", "checksum"}

func text(size int) []byte {
	out := make([]byte, size)
	var column, left uint64
	p, capital := 0, true
	for p < size {
		if left == 0 {
			left = 4 + next()%16
			capital = true
		}
		r := next()
		w := words[((r&63)*((r>>6)&63))>>6]
		if (r>>12)%16 == 0 {
			w = strconv.FormatUint((r>>16)%100000, 10)
		}
		for i := 0; i < len(w) && p < size; i++ {
			c := w[i]
			if i == 0 && capital && c >= 97 {
				c -= 32
			}
			out[p] = c
			p++
		}
		capital = false
		column += uint64(len(w))
		left--
		if left == 0 && p < size {
			out[p] = '.'
			p++
			column++
		}
		if p < size {
			if column >= 72 {
				out[p] = '\n'
				column = 0
			} else {
				out[p] = ' '
				column++
			}
			p++
		}
	}
	return out
}

var tags = [16]string{"alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota", "kappa", "lambda",
	"mu", "nu", "xi", "omicron", "pi"}

// put writes the n low bytes of v at b[p:], little-endian.
func put(b []byte, p int, v uint64, n int) {
	for i := 0; i < n; i++ {
		b[p+i] = byte(v >> (8 * i))
	}
}

func binary(size int) []byte {
	out := make([]byte, size)
	var t, v uint64 = 1700000000, 1 << 31
	for i := 0; i < size/32; i++ {
		p := i * 32
		r := next()
		t += r % 1000
		v = v + (r>>10)%201 - 100
		put(out, p, uint64(i), 4)
		put(out, p+4, t, 4)
		put(out, p+8, v, 4)
		put(out, p+12, ((r>>18)%8)*257, 2)
		put(out, p+14, 1<<((r>>21)%4), 2)
		tag := tags[(r>>23)%16]
		copy(out[p+16:p+24], tag)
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

// declaresChecksumAndSize says whether the frame descriptor (5th byte, RFC 8878) declares the
// checksum (bit 2) and the content size (Frame_Content_Size_flag, bits 7-6, or Single_Segment_flag,
// bit 5).
func declaresChecksumAndSize(frame []byte) bool {
	d := frame[4]
	return d&0x04 != 0 && (d>>6 != 0 || d&0x20 != 0)
}

func run(name string, data []byte, runs int) {
	size := len(data)
	fmt.Printf("%s: %d bytes, fnv %016x\n", name, size, fnv(data))
	d, err := zstd.NewReader(nil, zstd.WithDecoderConcurrency(1))
	if err != nil {
		panic(err)
	}
	defer d.Close()
	back := make([]byte, 0, size)
	for _, level := range []int{1, 3} {
		c, err := zstd.NewWriter(nil, zstd.WithEncoderLevel(zstd.EncoderLevelFromZstd(level)), zstd.WithEncoderCRC(true),
			zstd.WithEncoderConcurrency(1))
		if err != nil {
			panic(err)
		}
		frames := make([][]byte, runs+1)
		for k := range frames {
			frames[k] = make([]byte, 0, c.MaxEncodedSize(size))
		}
		bestC, bestD := time.Duration(math.MaxInt64), time.Duration(math.MaxInt64)
		for k := range frames {
			t0 := time.Now()
			frames[k] = c.EncodeAll(data, frames[k])
			if t := time.Since(t0); k > 0 {
				bestC = min(bestC, t)
			}
		}
		ok := true
		for k, z := range frames {
			t0 := time.Now()
			out, err := d.DecodeAll(z, back[:0])
			if t := time.Since(t0); k > 0 {
				bestD = min(bestD, t)
			}
			ok = err == nil && bytes.Equal(out, data) && declaresChecksumAndSize(z) && ok
		}
		check := "FAILED"
		if ok {
			check = "ok"
		}
		fmt.Printf("  level %d: round trip %s\n", level, check)
		zn := len(frames[0])
		fmt.Fprintf(os.Stderr, "go %s level %d: %d -> %d bytes, ratio %.3f, compress %.1f MB/s, decompress %.1f MB/s\n",
			name, level, size, zn, float64(size)/float64(zn), float64(size)/bestC.Seconds()/1e6,
			float64(size)/bestD.Seconds()/1e6)
		c.Close()
	}
}

// argument returns the i-th command-line argument, or fallback without one.
func argument(i, fallback int) int {
	if len(os.Args) <= i {
		return fallback
	}
	n, err := strconv.Atoi(os.Args[i])
	if err != nil {
		panic(err)
	}
	return n
}

func main() {
	mib, runs := argument(1, 8), argument(2, 10)
	if info, ok := debug.ReadBuildInfo(); ok {
		for _, m := range info.Deps {
			if m.Path == "github.com/klauspost/compress" {
				fmt.Fprintln(os.Stderr, m.Path, m.Version)
			}
		}
	}
	size := mib * 1048576
	run("text", text(size), runs)
	run("binary", binary(size), runs)
}
