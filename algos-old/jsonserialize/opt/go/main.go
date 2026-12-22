// jsonserialize, optimized table (see SPEC.md, section 5.4): the single-thread algorithm (see single/README.md),
// with the 10 rounds taken one by one from an atomic counter by BENCH_CPU goroutines (at most 10),
// each round with its own generator; the text of the last round is kept.
// Go version: a tree of nodes allocated one by one (objects: slice of (key, node) pairs; arrays:
// slice of nodes), written by a hand-written recursive serializer into a growing []byte, then a
// hand-written CRC-32 on a 256-entry table.
// 10 times, builds the document of n records and writes it in compact form; prints the size
// and the CRC-32 (IEEE) of the last text.
package main

import (
	"fmt"
	"os"
	"runtime"
	"strconv"
	"sync"
	"sync/atomic"
)

const rounds = 10

type kind uint8

const (
	kBool kind = iota
	kInt
	kFloat
	kString
	kArray
	kObject
)

type pair struct {
	key   string
	value *node
}

type node struct {
	kind    kind
	b       bool
	i       int64
	f       float64
	s       string
	items   []*node
	members []pair
}

type gen struct{ state uint64 }

func (g *gen) next() uint64 {
	g.state = g.state*6364136223846793005 + 1442695040888963407
	return g.state >> 33
}

func (o *node) put(key string, v *node) { o.members = append(o.members, pair{key, v}) }

func (g *gen) record(i uint64) *node {
	r := &node{kind: kObject}
	r.put("active", &node{kind: kBool, b: g.next()%2 == 0})
	r.put("big", &node{kind: kInt, i: int64(g.next()%1000000007) * 1000})
	r.put("id", &node{kind: kInt, i: int64(i)})
	r.put("name", &node{kind: kString, s: "user-" + strconv.FormatUint(g.next()%1000000, 10)})
	depth := &node{kind: kObject}
	depth.put("value", &node{kind: kInt, i: int64(i % 1000)})
	nested := &node{kind: kObject}
	nested.put("depth", depth)
	r.put("nested", nested)
	if i%16 == 0 {
		r.put("note", &node{kind: kString, s: "line\n\"quoted\"\\end"})
	} else {
		r.put("note", &node{kind: kString, s: "note " + strconv.FormatUint(i, 10)})
	}
	scores := &node{kind: kArray}
	for k := 0; k < 4; k++ {
		scores.items = append(scores.items, &node{kind: kFloat, f: float64(2*(g.next()%200000)+1) / 4.0})
	}
	r.put("scores", scores)
	count := g.next() % 4
	tags := &node{kind: kArray}
	for k := uint64(0); k < count; k++ {
		tags.items = append(tags.items, &node{kind: kString, s: "t" + strconv.FormatUint(g.next()%50, 10)})
	}
	r.put("tags", tags)
	return r
}

func build(n uint64) *node {
	g := &gen{state: 42}
	root := &node{kind: kObject}
	root.put("count", &node{kind: kInt, i: int64(n)})
	records := &node{kind: kArray}
	for i := uint64(0); i < n; i++ {
		records.items = append(records.items, g.record(i))
	}
	root.put("records", records)
	return root
}

const hex = "0123456789abcdef"

func appendString(out []byte, s string) []byte {
	out = append(out, '"')
	for k := 0; k < len(s); k++ {
		c := s[k]
		switch {
		case c == '"':
			out = append(out, '\\', '"')
		case c == '\\':
			out = append(out, '\\', '\\')
		case c == '\n':
			out = append(out, '\\', 'n')
		case c == '\r':
			out = append(out, '\\', 'r')
		case c == '\t':
			out = append(out, '\\', 't')
		case c < 0x20:
			out = append(out, '\\', 'u', '0', '0', hex[c>>4], hex[c&15])
		default:
			out = append(out, c)
		}
	}
	return append(out, '"')
}

func serialize(out []byte, n *node) []byte {
	switch n.kind {
	case kBool:
		if n.b {
			return append(out, "true"...)
		}
		return append(out, "false"...)
	case kInt:
		return strconv.AppendInt(out, n.i, 10)
	case kFloat:
		// 'f', -1: the shortest text that reads back the same double, never an exponent.
		return strconv.AppendFloat(out, n.f, 'f', -1, 64)
	case kString:
		return appendString(out, n.s)
	case kArray:
		out = append(out, '[')
		for k, v := range n.items {
			if k > 0 {
				out = append(out, ',')
			}
			out = serialize(out, v)
		}
		return append(out, ']')
	default:
		out = append(out, '{')
		for k, m := range n.members {
			if k > 0 {
				out = append(out, ',')
			}
			out = appendString(out, m.key)
			out = append(out, ':')
			out = serialize(out, m.value)
		}
		return append(out, '}')
	}
}

func main() {
	n := uint64(1000)
	if len(os.Args) > 1 {
		n, _ = strconv.ParseUint(os.Args[1], 10, 64)
	}
	workers := runtime.NumCPU()
	if c, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && c > 0 {
		workers = c
	}
	workers = min(workers, rounds)
	var next atomic.Int32
	var text []byte
	var wg sync.WaitGroup
	for range workers {
		wg.Go(func() {
			for round := int(next.Add(1)) - 1; round < rounds; round = int(next.Add(1)) - 1 {
				t := serialize(nil, build(n))
				if round == rounds-1 {
					text = t
				}
			}
		})
	}
	wg.Wait()
	var table [256]uint32
	for k := range table {
		c := uint32(k)
		for j := 0; j < 8; j++ {
			if c&1 != 0 {
				c = 0xEDB88320 ^ (c >> 1)
			} else {
				c >>= 1
			}
		}
		table[k] = c
	}
	crc := uint32(0xFFFFFFFF)
	for _, b := range text {
		crc = table[byte(crc)^b] ^ (crc >> 8)
	}
	fmt.Printf("bytes=%d crc32=%d\n", len(text), crc^0xFFFFFFFF)
}
