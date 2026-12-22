// jsonserialize, table single (SPEC.md, annex A.6), Go, no library. 10 times: builds the document
// of n records (generator from state 42) as a tree of nodes allocated one by one (the dynamic type
// of a node is its kind; objects: slice of (key, node) pairs in insertion order, arrays: slice of
// nodes, every slice born empty and grown by append), writes it with a hand-written recursive
// serializer into a []byte born empty (strings escaped by hand, numbers through strconv's
// AppendInt and AppendFloat), then drops the tree. Prints the bytes of the 10 texts and the CRC-32
// (IEEE, hand-written on a 256-entry table) of the last one.
package main

import (
	"fmt"
	"os"
	"strconv"
)

// A node, allocated one by one: a pointer to one of the six types below, its kind.
type node any

type (
	boolNode   struct{ v bool }
	intNode    struct{ v int64 }
	floatNode  struct{ v float64 }
	stringNode struct{ v string }
	arrayNode  struct{ items []node }
	objectNode struct{ members []pair } // insertion order, no hash table
)

type pair struct {
	key   string
	value node
}

func (o *objectNode) put(key string, value node) { o.members = append(o.members, pair{key, value}) }

// gen: state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
type gen struct{ state uint64 }

func (g *gen) next() uint64 {
	g.state = g.state*6364136223846793005 + 1442695040888963407
	return g.state >> 33
}

// record is record i, members in alphabetical order, each draw in writing order (the count of
// tags before the tags).
func (g *gen) record(i int) node {
	r := &objectNode{}
	r.put("active", &boolNode{g.next()%2 == 0})
	r.put("big", &intNode{int64(g.next()%1000000007) * 1000})
	r.put("id", &intNode{int64(i)})
	r.put("name", &stringNode{"user-" + strconv.FormatUint(g.next()%1000000, 10)})
	depth := &objectNode{}
	depth.put("value", &intNode{int64(i % 1000)})
	nested := &objectNode{}
	nested.put("depth", depth)
	r.put("nested", nested)
	note := "line\n\"quoted\"\\end"
	if i%16 != 0 {
		note = "note " + strconv.Itoa(i)
	}
	r.put("note", &stringNode{note})
	scores := &arrayNode{}
	for range 4 {
		scores.items = append(scores.items, &floatNode{float64(2*(g.next()%200000)+1) / 4.0})
	}
	r.put("scores", scores)
	count := g.next() % 4
	tags := &arrayNode{}
	for range count {
		tags.items = append(tags.items, &stringNode{"t" + strconv.FormatUint(g.next()%50, 10)})
	}
	r.put("tags", tags)
	return r
}

func build(n int) node {
	g := gen{state: 42}
	records := &arrayNode{}
	for i := range n {
		records.items = append(records.items, g.record(i))
	}
	root := &objectNode{}
	root.put("count", &intNode{int64(n)})
	root.put("records", records)
	return root
}

const hex = "0123456789abcdef"

// appendString writes s between quotes: \" \\ \n \r \t, \u00xx for the other bytes under 0x20, the
// rest as is.
func appendString(out []byte, s string) []byte {
	out = append(out, '"')
	for k := 0; k < len(s); k++ {
		switch c := s[k]; {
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

func write(out []byte, n node) []byte {
	switch n := n.(type) {
	case *boolNode:
		if n.v {
			return append(out, "true"...)
		}
		return append(out, "false"...)
	case *intNode:
		return strconv.AppendInt(out, n.v, 10)
	case *floatNode:
		// 'f', -1: the shortest text that reads back the same double, never an exponent.
		return strconv.AppendFloat(out, n.v, 'f', -1, 64)
	case *stringNode:
		return appendString(out, n.v)
	case *arrayNode:
		out = append(out, '[')
		for k, v := range n.items {
			if k > 0 {
				out = append(out, ',')
			}
			out = write(out, v)
		}
		return append(out, ']')
	case *objectNode:
		out = append(out, '{')
		for k, m := range n.members {
			if k > 0 {
				out = append(out, ',')
			}
			out = appendString(out, m.key)
			out = append(out, ':')
			out = write(out, m.value)
		}
		return append(out, '}')
	}
	panic(fmt.Sprintf("not a node: %T", n))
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
		tree := build(n)
		text := write(nil, tree)
		bytes += len(text)
		last = text
	}
	fmt.Printf("bytes=%d crc32=%d\n", bytes, crc32(last))
}
