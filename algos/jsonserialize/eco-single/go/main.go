// jsonserialize, table eco-single (SPEC.md, annex A.6), Go: encoding/json of the standard library
// (§6.4, level 1), used as its users use it: the document is built in its own struct types (fields
// declared in alphabetical order, named by their json tags), then written by json.Marshal with its
// default settings. 10 times: builds the document of n records (generator from state 42) and
// writes it in compact UTF-8. Prints the bytes of the 10 texts and the CRC-32 (IEEE, the single's:
// hand-written on a 256-entry table) of the last one.
package main

import (
	"encoding/json"
	"fmt"
	"os"
	"strconv"
)

// The document; encoding/json writes the fields in this order, the alphabetical one.
type document struct {
	Count   int64    `json:"count"`
	Records []record `json:"records"`
}

type record struct {
	Active bool      `json:"active"`
	Big    int64     `json:"big"`
	ID     int64     `json:"id"`
	Name   string    `json:"name"`
	Nested nested    `json:"nested"`
	Note   string    `json:"note"`
	Scores []float64 `json:"scores"`
	Tags   []string  `json:"tags"`
}

type nested struct {
	Depth depth `json:"depth"`
}

type depth struct {
	Value int64 `json:"value"`
}

// gen: state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
type gen struct{ state uint64 }

func (g *gen) next() uint64 {
	g.state = g.state*6364136223846793005 + 1442695040888963407
	return g.state >> 33
}

// record is record i, each draw in writing order (the count of tags before the tags).
func (g *gen) record(i int) record {
	r := record{ID: int64(i), Nested: nested{depth{int64(i % 1000)}}}
	r.Active = g.next()%2 == 0
	r.Big = int64(g.next()%1000000007) * 1000
	r.Name = "user-" + strconv.FormatUint(g.next()%1000000, 10)
	r.Note = "line\n\"quoted\"\\end"
	if i%16 != 0 {
		r.Note = "note " + strconv.Itoa(i)
	}
	r.Scores = make([]float64, 4)
	for k := range r.Scores {
		r.Scores[k] = float64(2*(g.next()%200000)+1) / 4.0
	}
	r.Tags = make([]string, g.next()%4) // never nil: encoding/json writes a nil slice as null
	for k := range r.Tags {
		r.Tags[k] = "t" + strconv.FormatUint(g.next()%50, 10)
	}
	return r
}

func build(n int) document {
	g := gen{state: 42}
	records := make([]record, n)
	for i := range records {
		records[i] = g.record(i)
	}
	return document{Count: int64(n), Records: records}
}

// crc32 is the CRC-32 (IEEE) of text: the table of the reflected polynomial 0xEDB88320, then one
// step per byte.
func crc32(text []byte) uint32 {
	var table [256]uint32
	for k := range table {
		c := uint32(k)
		for range 8 {
			if c&1 != 0 {
				c = 0xEDB88320 ^ (c >> 1)
			} else {
				c >>= 1
			}
		}
		table[k] = c
	}
	crc := uint32(0xFFFFFFFF)
	for _, o := range text {
		crc = table[(crc^uint32(o))&0xFF] ^ (crc >> 8)
	}
	return crc ^ 0xFFFFFFFF
}

func main() {
	n := 1000
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			fmt.Fprintln(os.Stderr, "n: a number:", err)
			os.Exit(2)
		}
	}
	bytes := 0
	var last []byte
	for range 10 {
		text, err := json.Marshal(build(n))
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		bytes += len(text)
		last = text
	}
	fmt.Printf("bytes=%d crc32=%d\n", bytes, crc32(last))
}
