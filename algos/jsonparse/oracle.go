// Oracle for jsonparse (SPEC.md §8, annex A.5): prints, byte for byte, the line every
// jsonparse program must print, "bytes=… objects=… arrays=… strings=… stringBytes=… trues=…
// integers=… quarters=…". It is written from the annex, not from the benchmark's programs: the
// document follows the annex, encoding/json writes the text and parses it 10 times, and each
// tree is walked as the annex says, the counters adding up over the 10 walks.
//
// Run from the repository root: go run algos/jsonparse/oracle.go [n]   (n = 1000 if absent)
package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"log"
	"os"
	"strconv"
	"strings"
)

// Fields are declared in alphabetical order, the annex's member order.
type document struct {
	Count   int      `json:"count"`
	Records []record `json:"records"`
}

type record struct {
	Active bool   `json:"active"`
	Big    uint64 `json:"big"`
	ID     int    `json:"id"`
	Name   string `json:"name"`
	Nested struct {
		Depth struct {
			Value int `json:"value"`
		} `json:"depth"`
	} `json:"nested"`
	Note   string     `json:"note"`
	Scores [4]float64 `json:"scores"`
	Tags   []string   `json:"tags"`
}

// build returns the document of n records; each draw r is taken in writing order.
func build(n int) document {
	state := uint64(42)
	next := func() uint64 {
		state = state*6364136223846793005 + 1442695040888963407
		return state >> 33
	}
	doc := document{Count: n, Records: make([]record, n)}
	for i := range doc.Records {
		rec := &doc.Records[i]
		rec.Active = next()%2 == 0
		rec.Big = (next() % 1000000007) * 1000
		rec.ID = i
		rec.Name = "user-" + strconv.FormatUint(next()%1000000, 10)
		rec.Nested.Depth.Value = i % 1000
		rec.Note = "note " + strconv.Itoa(i)
		if i%16 == 0 {
			rec.Note = "line\n\"quoted\"\\end"
		}
		for j := range rec.Scores {
			rec.Scores[j] = float64(2*(next()%200000)+1) / 4.0
		}
		rec.Tags = make([]string, next()%4) // never nil: encoding/json writes a nil slice as null
		for j := range rec.Tags {
			rec.Tags[j] = "t" + strconv.FormatUint(next()%50, 10)
		}
	}
	return doc
}

// write returns the compact UTF-8 text of doc. encoding/json escapes as the annex does for
// every character of this document (it differs on <, > and &, switched off here, and on
// \b, \f, U+2028 and U+2029, which never occur); a float64 is written in its shortest form,
// without exponent between 1e-6 and 1e21.
func write(doc document) []byte {
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	if err := enc.Encode(doc); err != nil {
		log.Fatal(err)
	}
	return bytes.TrimSuffix(buf.Bytes(), []byte("\n")) // Encode ends the text with a newline
}

type counters struct{ objects, arrays, strings, stringBytes, trues, integers, quarters int64 }

// walk visits a tree of encoding/json's generic values, numbers kept as json.Number.
func (c *counters) walk(v any) {
	switch v := v.(type) {
	case map[string]any:
		c.objects++
		for key, value := range v {
			c.stringBytes += int64(len(key))
			c.walk(value)
		}
	case []any:
		c.arrays++
		for _, e := range v {
			c.walk(e)
		}
	case string:
		c.strings++
		c.stringBytes += int64(len(v))
	case json.Number:
		if strings.ContainsAny(string(v), ".eE") { // a real; otherwise an int64 (annex A.5)
			f, err := v.Float64()
			if err != nil {
				log.Fatal(err)
			}
			c.quarters += int64(f * 4) // the conversion truncates toward zero
		} else {
			i, err := v.Int64()
			if err != nil {
				log.Fatal(err)
			}
			c.integers += i
		}
	case bool:
		if v {
			c.trues++
		}
	}
}

func main() {
	n := 1000
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			log.Fatal(err)
		}
	}
	text := write(build(n))
	var c counters
	for range 10 {
		dec := json.NewDecoder(bytes.NewReader(text))
		dec.UseNumber() // keeps the text of a number, to tell integers from reals
		var tree any
		if err := dec.Decode(&tree); err != nil {
			log.Fatal(err)
		}
		c.walk(tree)
	}
	fmt.Printf("bytes=%d objects=%d arrays=%d strings=%d stringBytes=%d trues=%d integers=%d quarters=%d\n",
		10*len(text), c.objects, c.arrays, c.strings, c.stringBytes, c.trues, c.integers, c.quarters)
}
