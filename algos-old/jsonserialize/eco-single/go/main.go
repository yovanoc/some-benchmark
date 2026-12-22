// jsonserialize, single-threaded, table eco-single (see eco-single/README.md), Go version:
// encoding/json of the standard library, used as its users use it: the document is built in its
// structs, then marshalled.
// 10 times, builds the document of n records and writes it in compact form; prints the size and
// the CRC-32 (IEEE) of the last text.
package main

import (
	"encoding/json"
	"fmt"
	"hash/crc32"
	"os"
	"strconv"
)

type gen struct{ state uint64 }

func (g *gen) next() uint64 {
	g.state = g.state*6364136223846793005 + 1442695040888963407
	return g.state >> 33
}

// The document of n records (eco-single/README.md); encoding/json writes the fields in this order.
type depth struct {
	Value int64 `json:"value"`
}

type nested struct {
	Depth depth `json:"depth"`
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

type document struct {
	Count   int64    `json:"count"`
	Records []record `json:"records"`
}

func (g *gen) record(i uint64) record {
	var r record
	r.Active = g.next()%2 == 0
	r.Big = int64(g.next()%1000000007) * 1000
	r.ID = int64(i)
	r.Name = "user-" + strconv.FormatUint(g.next()%1000000, 10)
	r.Nested.Depth.Value = int64(i % 1000)
	if i%16 == 0 {
		r.Note = "line\n\"quoted\"\\end"
	} else {
		r.Note = "note " + strconv.FormatUint(i, 10)
	}
	r.Scores = make([]float64, 4)
	for k := range r.Scores {
		r.Scores[k] = float64(2*(g.next()%200000)+1) / 4.0
	}
	r.Tags = make([]string, g.next()%4)
	for k := range r.Tags {
		r.Tags[k] = "t" + strconv.FormatUint(g.next()%50, 10)
	}
	return r
}

func build(n uint64) document {
	g := &gen{state: 42}
	records := make([]record, n)
	for i := range records {
		records[i] = g.record(uint64(i))
	}
	return document{Count: int64(n), Records: records}
}

func main() {
	n := uint64(1000)
	if len(os.Args) > 1 {
		n, _ = strconv.ParseUint(os.Args[1], 10, 64)
	}
	var text []byte
	for round := 0; round < 10; round++ {
		var err error
		text, err = json.Marshal(build(n))
		if err != nil {
			panic(err)
		}
	}
	fmt.Printf("bytes=%d crc32=%d\n", len(text), crc32.ChecksumIEEE(text))
}
