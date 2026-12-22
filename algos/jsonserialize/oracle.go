// Oracle for jsonserialize (SPEC.md §8, annex A.6): prints, byte for byte, the line every
// jsonserialize program must print, "bytes={bytes of the 10 texts} crc32={CRC-32 of the last}".
// It is written from the annex, not from the benchmark's programs: the document follows the
// annex, encoding/json writes it and hash/crc32 (IEEE) checksums it.
//
// Run from the repository root: go run algos/jsonserialize/oracle.go [n]   (n = 1000 if absent)
package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"hash/crc32"
	"log"
	"os"
	"strconv"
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

func main() {
	n := 1000
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			log.Fatal(err)
		}
	}
	total := 0
	var text []byte
	for range 10 {
		text = write(build(n))
		total += len(text)
	}
	fmt.Printf("bytes=%d crc32=%d\n", total, crc32.ChecksumIEEE(text))
}
