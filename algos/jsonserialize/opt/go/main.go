// jsonserialize, table opt (SPEC.md §5.4 and annex A.6), Go, no library. The single's algorithm,
// one round after the other: 10 times, builds the document of n records (generator from state 42)
// as a tree of nodes allocated one by one (the dynamic type of a node is its kind; objects: slice
// of (key, node) pairs in insertion order, arrays: slice of nodes, every slice born empty and grown
// by append), writes it with the hand-written recursive serializer into a []byte born empty
// (strings escaped by hand, numbers through strconv's AppendInt and AppendFloat), then drops the
// tree. Prints the bytes of the 10 texts and the CRC-32 (IEEE, hand-written on a 256-entry table)
// of the last one.
// One feature of §5.4, family 1, inside each round, with BENCH_CPU goroutines and contiguous
// blocks of records: the generator runs on the main goroutine, in order, and keeps its draws (as
// fasta's multi does); each goroutine builds one block of records from them, appended in order to
// the records array. The serializer splits an array of at least parMin elements into blocks, each
// written by its own goroutine into its own buffer, appended in order to the text.
package main

import (
	"fmt"
	"os"
	"runtime"
	"strconv"
	"sync"
)

// parMin is the smallest array whose elements are written by several goroutines.
const parMin = 256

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

// keep appends the draws of one record to out, in writing order: active, big, name and the 4
// scores, the count of tags, then the tags. r < 2^31 fits in a uint32.
func (g *gen) keep(out []uint32) []uint32 {
	for range 7 {
		out = append(out, uint32(g.next()))
	}
	count := g.next()
	out = append(out, uint32(count))
	for range count % 4 {
		out = append(out, uint32(g.next()))
	}
	return out
}

// draws are the draws of a block of records, taken in order.
type draws []uint32

func (d *draws) next() uint64 {
	r := (*d)[0]
	*d = (*d)[1:]
	return uint64(r)
}

// record is record i, members in alphabetical order, as in the single.
func (d *draws) record(i int) node {
	r := &objectNode{}
	r.put("active", &boolNode{d.next()%2 == 0})
	r.put("big", &intNode{int64(d.next()%1000000007) * 1000})
	r.put("id", &intNode{int64(i)})
	r.put("name", &stringNode{"user-" + strconv.FormatUint(d.next()%1000000, 10)})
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
		scores.items = append(scores.items, &floatNode{float64(2*(d.next()%200000)+1) / 4.0})
	}
	r.put("scores", scores)
	count := d.next() % 4
	tags := &arrayNode{}
	for range count {
		tags.items = append(tags.items, &stringNode{"t" + strconv.FormatUint(d.next()%50, 10)})
	}
	r.put("tags", tags)
	return r
}

// block returns block j of the t contiguous blocks of 0..size: [lo, hi).
func block(j, t, size int) (lo, hi int) { return j * size / t, (j + 1) * size / t }

func build(n, t int) node {
	g := gen{state: 42}
	var all []uint32
	var starts []int // the first draw of each block, then the end
	for j := range t {
		starts = append(starts, len(all))
		lo, hi := block(j, t, n)
		for range hi - lo {
			all = g.keep(all)
		}
	}
	starts = append(starts, len(all))
	parts := make([][]node, t)
	var wg sync.WaitGroup
	for j := range t {
		wg.Go(func() {
			d := draws(all[starts[j]:starts[j+1]])
			lo, hi := block(j, t, n)
			var part []node
			for i := lo; i < hi; i++ {
				part = append(part, d.record(i))
			}
			parts[j] = part
		})
	}
	wg.Wait()
	records := &arrayNode{}
	for _, part := range parts {
		records.items = append(records.items, part...)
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

// write is the serializer of the single; with t > 1, the elements of a large array are split into
// t contiguous blocks, each written by its own goroutine into its own buffer, appended in order.
func write(out []byte, n node, t int) []byte {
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
		if t > 1 && len(n.items) >= parMin {
			parts := make([][]byte, t)
			var wg sync.WaitGroup
			for j := range t {
				wg.Go(func() {
					lo, hi := block(j, t, len(n.items))
					var part []byte
					for k := lo; k < hi; k++ {
						if k > 0 {
							part = append(part, ',')
						}
						part = write(part, n.items[k], 1)
					}
					parts[j] = part
				})
			}
			wg.Wait()
			for _, part := range parts {
				out = append(out, part...)
			}
		} else {
			for k, v := range n.items {
				if k > 0 {
					out = append(out, ',')
				}
				out = write(out, v, t)
			}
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
			out = write(out, m.value, t)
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

// threads is BENCH_CPU when it holds a positive number, else the processors available.
func threads() int {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return t
	}
	return runtime.NumCPU()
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
	t := threads()
	bytes := 0
	var last []byte
	for range 10 {
		tree := build(n, t)
		text := write(nil, tree, t)
		bytes += len(text)
		last = text
	}
	fmt.Printf("bytes=%d crc32=%d\n", bytes, crc32(last))
}
