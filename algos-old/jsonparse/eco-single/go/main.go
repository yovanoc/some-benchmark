// jsonparse, single-threaded, table eco-single (see eco-single/README.md), Go version: encoding/json
// of the standard library, used as its users use it: the text is decoded into the structs of the
// document (json.Unmarshal), then walked.
// Builds the document of n records, writes it once, then parses the text 10 times and walks each
// document; prints the size of the text and the totals of the last walk.
package main

import (
	"encoding/json"
	"fmt"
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

type walk struct {
	objects, arrays, strs, stringBytes, trues uint64
	integers, quarters                        int64
}

// Bytes of the member names of each object.
var (
	documentKeys = uint64(len("count") + len("records"))
	recordKeys   = uint64(len("active") + len("big") + len("id") + len("name") + len("nested") + len("note") + len("scores") + len("tags"))
	nestedKeys   = uint64(len("depth"))
	depthKeys    = uint64(len("value"))
)

func (w *walk) document(d *document) {
	w.objects++
	w.arrays++
	w.stringBytes += documentKeys
	w.integers += d.Count
	for i := range d.Records {
		r := &d.Records[i]
		w.objects += 3 // the record, nested and depth
		w.arrays += 2  // scores and tags
		w.stringBytes += recordKeys + nestedKeys + depthKeys
		if r.Active {
			w.trues++
		}
		w.integers += r.Big + r.ID + r.Nested.Depth.Value
		w.strs += 2 + uint64(len(r.Tags))
		w.stringBytes += uint64(len(r.Name) + len(r.Note))
		for _, s := range r.Scores {
			w.quarters += int64(s * 4.0)
		}
		for _, t := range r.Tags {
			w.stringBytes += uint64(len(t))
		}
	}
}

func main() {
	n := uint64(1000)
	if len(os.Args) > 1 {
		n, _ = strconv.ParseUint(os.Args[1], 10, 64)
	}
	text, err := json.Marshal(build(n))
	if err != nil {
		panic(err)
	}
	var last walk
	for round := 0; round < 10; round++ {
		var d document
		if err := json.Unmarshal(text, &d); err != nil {
			panic(err)
		}
		var w walk
		w.document(&d)
		last = w
	}
	fmt.Printf("bytes=%d objects=%d arrays=%d strings=%d stringBytes=%d trues=%d integers=%d quarters=%d\n",
		len(text), last.objects, last.arrays, last.strs, last.stringBytes, last.trues, last.integers, last.quarters)
}
