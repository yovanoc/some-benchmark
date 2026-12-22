// jsonparse, table eco-single (SPEC.md, annex A.5), Go: encoding/json of the standard library
// (§6.4, level 1), used as its users use it: typed decoding (json.Unmarshal) into the structs of the
// document, default options. Builds the document of n records and writes it once with json.Marshal,
// then 10 times: decodes the text into a new document, walks its fields in document order (the
// name of a member is the JSON name of its field) and leaves it to the garbage collector. Prints
// the length of the text and the counters summed over the 10 walks.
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

// record returns record i, each draw in writing order (the count of tags before the tags).
func (g *gen) record(i uint64) record {
	active := g.next()%2 == 0
	big := int64(g.next()%1000000007) * 1000
	name := "user-" + strconv.FormatUint(g.next()%1000000, 10)
	note := "note " + strconv.FormatUint(i, 10)
	if i%16 == 0 {
		note = "line\n\"quoted\"\\end"
	}
	scores := make([]float64, 4)
	for k := range scores {
		scores[k] = float64(2*(g.next()%200000)+1) / 4.0
	}
	tags := make([]string, g.next()%4) // never nil: encoding/json writes a nil slice as null
	for k := range tags {
		tags[k] = "t" + strconv.FormatUint(g.next()%50, 10)
	}
	return record{Active: active, Big: big, ID: int64(i), Name: name, Nested: nested{depth{int64(i % 1000)}},
		Note: note, Scores: scores, Tags: tags}
}

func build(n uint64) document {
	g := gen{42}
	d := document{Count: int64(n), Records: make([]record, n)}
	for i := range d.Records {
		d.Records[i] = g.record(uint64(i))
	}
	return d
}

type counters struct {
	objects, arrays, strings, stringBytes, trues uint64
	integers, quarters                           int64
}

// member counts a member: the bytes of its name.
func (c *counters) member(name string) {
	c.stringBytes += uint64(len(name))
}

func (c *counters) str(s string) {
	c.strings++
	c.stringBytes += uint64(len(s))
}

func (c *counters) document(d *document) {
	c.objects++
	c.member("count")
	c.integers += d.Count
	c.member("records")
	c.arrays++
	for i := range d.Records {
		c.record(&d.Records[i])
	}
}

func (c *counters) record(r *record) {
	c.objects++
	c.member("active")
	if r.Active {
		c.trues++
	}
	c.member("big")
	c.integers += r.Big
	c.member("id")
	c.integers += r.ID
	c.member("name")
	c.str(r.Name)
	c.member("nested")
	c.nested(&r.Nested)
	c.member("note")
	c.str(r.Note)
	c.member("scores")
	c.arrays++
	for _, s := range r.Scores {
		c.quarters += int64(s * 4) // the conversion truncates toward zero
	}
	c.member("tags")
	c.arrays++
	for _, t := range r.Tags {
		c.str(t)
	}
}

func (c *counters) nested(n *nested) {
	c.objects++
	c.member("depth")
	c.depth(&n.Depth)
}

func (c *counters) depth(d *depth) {
	c.objects++
	c.member("value")
	c.integers += d.Value
}

func main() {
	n := uint64(1000)
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.ParseUint(os.Args[1], 10, 64); err != nil {
			fmt.Fprintln(os.Stderr, "n: a number:", err)
			os.Exit(2)
		}
	}
	text, err := json.Marshal(build(n))
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	var c counters
	for range 10 {
		var d document // a new document each round
		if err := json.Unmarshal(text, &d); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		c.document(&d)
	}
	fmt.Printf("bytes=%d objects=%d arrays=%d strings=%d stringBytes=%d trues=%d integers=%d quarters=%d\n",
		10*len(text), // the bytes of the 10 analyses
		c.objects, c.arrays, c.strings, c.stringBytes, c.trues, c.integers, c.quarters)
}
