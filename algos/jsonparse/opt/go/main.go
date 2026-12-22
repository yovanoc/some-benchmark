// jsonparse, opt table (SPEC.md §5.4, annex A.5): a copy of the single program, as §5.4 allows
// when no family gains 3 %; the trials and their measurements are in JOURNAL.md. The walk of the
// records split into BENCH_CPU blocks, each on its own goroutine (family 1), took 0.987 × the
// single's time on the bench machine: the parse, sequential, takes most of the time, and the
// rounds may not run in parallel (§5.4). Splitting the parse itself would need an extra pass
// over the text to find where the records start, which is more work. Go has no standard arena
// (family 7), and GOGC is runtime tuning, which §5.4 forbids. The single's description follows.
//
// jsonparse, table single (SPEC.md, annex A.5), Go, no library. The program writes the document of
// n records itself as compact JSON (members in alphabetical order, every string through an escaping
// function, numbers in the standard library's shortest form) into a byte slice, then 10 times:
// parses the text with a hand-written recursive-descent parser (one function per kind of value)
// into a tree of nodes allocated one by one (the dynamic type of a node is its kind; objects: slice
// of (key, node) pairs in text order, arrays: slice of nodes, strings decoded into their own
// buffer), walks the tree recursively and leaves it to the garbage collector. Prints the length of
// the text and the counters summed over the 10 walks.
package main

import (
	"fmt"
	"math"
	"os"
	"strconv"
	"unicode/utf8"
)

// ---- Writing the document ----

// gen: state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
type gen struct{ state uint64 }

func (g *gen) next() uint64 {
	g.state = g.state*6364136223846793005 + 1442695040888963407
	return g.state >> 33
}

// putStr appends a JSON string: \" \\ \n \r \t, \u00xx for the other control characters.
func putStr(b []byte, s string) []byte {
	b = append(b, '"')
	for i := 0; i < len(s); i++ {
		switch c := s[i]; {
		case c == '"':
			b = append(b, `\"`...)
		case c == '\\':
			b = append(b, `\\`...)
		case c == '\n':
			b = append(b, `\n`...)
		case c == '\r':
			b = append(b, `\r`...)
		case c == '\t':
			b = append(b, `\t`...)
		case c < 0x20:
			b = fmt.Appendf(b, `\u%04x`, c)
		default:
			b = append(b, c)
		}
	}
	return append(b, '"')
}

// key appends the byte before a member ('{' or ','), its name and the colon.
func key(b []byte, before byte, name string) []byte {
	b = append(b, before)
	b = putStr(b, name)
	return append(b, ':')
}

// record appends record i, each draw of the generator in writing order (the count of tags before
// the tags).
func record(b []byte, g *gen, i uint64) []byte {
	b = key(b, '{', "active")
	b = strconv.AppendBool(b, g.next()%2 == 0)
	b = key(b, ',', "big")
	b = strconv.AppendInt(b, int64(g.next()%1000000007)*1000, 10)
	b = key(b, ',', "id")
	b = strconv.AppendInt(b, int64(i), 10)
	b = key(b, ',', "name")
	b = putStr(b, "user-"+strconv.FormatUint(g.next()%1000000, 10))
	b = key(b, ',', "nested")
	b = key(b, '{', "depth")
	b = key(b, '{', "value")
	b = strconv.AppendInt(b, int64(i%1000), 10)
	b = append(b, "}}"...)
	b = key(b, ',', "note")
	if i%16 == 0 {
		b = putStr(b, "line\n\"quoted\"\\end")
	} else {
		b = putStr(b, "note "+strconv.FormatUint(i, 10))
	}
	b = key(b, ',', "scores")
	b = append(b, '[')
	for k := 0; k < 4; k++ {
		if k > 0 {
			b = append(b, ',')
		}
		// 'f' with precision -1: the shortest text that reads back the same float64, no exponent.
		b = strconv.AppendFloat(b, float64(2*(g.next()%200000)+1)/4.0, 'f', -1, 64)
	}
	b = append(b, ']')
	b = key(b, ',', "tags")
	b = append(b, '[')
	count := g.next() % 4
	for k := uint64(0); k < count; k++ {
		if k > 0 {
			b = append(b, ',')
		}
		b = putStr(b, "t"+strconv.FormatUint(g.next()%50, 10))
	}
	return append(b, "]}"...)
}

func document(n uint64) []byte {
	g := gen{42}
	var b []byte
	b = key(b, '{', "count")
	b = strconv.AppendInt(b, int64(n), 10)
	b = key(b, ',', "records")
	b = append(b, '[')
	for i := uint64(0); i < n; i++ {
		if i > 0 {
			b = append(b, ',')
		}
		b = record(b, &g, i)
	}
	return append(b, "]}"...)
}

// ---- The tree and its parser ----

// node is a node of the tree, allocated one by one; its dynamic type is its kind.
type node any

type member struct {
	key   []byte // decoded UTF-8
	value node
}

type (
	objectNode  struct{ members []member } // in text order, no hash table
	arrayNode   struct{ items []node }
	stringNode  struct{ bytes []byte } // decoded UTF-8
	integerNode struct{ value int64 }
	realNode    struct{ value float64 }
	// One byte each: Go gives every allocation of size zero the same address, without allocating.
	trueNode  struct{ _ byte }
	falseNode struct{ _ byte }
	nullNode  struct{ _ byte }
)

type parser struct {
	s []byte
	i int
}

// fail stops the program: a panic writes the message on standard error and exits with status 2.
// Its result lets the functions that return a node write return p.fail().
func (p *parser) fail() node {
	panic(fmt.Sprintf("invalid JSON at byte %d", p.i))
}

// peek returns the current byte, 0 past the end.
func (p *parser) peek() byte {
	if p.i < len(p.s) {
		return p.s[p.i]
	}
	return 0
}

func (p *parser) ws() {
	for {
		switch p.peek() {
		case ' ', '\t', '\n', '\r':
			p.i++
		default:
			return
		}
	}
}

func (p *parser) expect(c byte) {
	if p.peek() != c {
		p.fail()
	}
	p.i++
}

func (p *parser) value() node {
	p.ws()
	switch p.peek() {
	case '{':
		return p.object()
	case '[':
		return p.array()
	case '"':
		return &stringNode{p.string()}
	case 't':
		return p.literal("true", &trueNode{})
	case 'f':
		return p.literal("false", &falseNode{})
	case 'n':
		return p.literal("null", &nullNode{})
	case '-', '0', '1', '2', '3', '4', '5', '6', '7', '8', '9':
		return p.number()
	}
	return p.fail()
}

func (p *parser) object() node {
	p.expect('{')
	var members []member
	p.ws()
	if p.peek() == '}' {
		p.i++
		return &objectNode{members}
	}
	for {
		p.ws()
		key := p.string()
		p.ws()
		p.expect(':')
		members = append(members, member{key, p.value()})
		p.ws()
		switch p.peek() {
		case ',':
			p.i++
		case '}':
			p.i++
			return &objectNode{members}
		default:
			return p.fail()
		}
	}
}

func (p *parser) array() node {
	p.expect('[')
	var items []node
	p.ws()
	if p.peek() == ']' {
		p.i++
		return &arrayNode{items}
	}
	for {
		items = append(items, p.value())
		p.ws()
		switch p.peek() {
		case ',':
			p.i++
		case ']':
			p.i++
			return &arrayNode{items}
		default:
			return p.fail()
		}
	}
}

// string returns the string at the current quote, decoded into a buffer of its raw length (the
// decoded text is never longer); it ends after the closing quote.
func (p *parser) string() []byte {
	p.expect('"')
	end := p.i
	for {
		if end >= len(p.s) {
			p.i = end
			p.fail() // the end of the text
		}
		c := p.s[end]
		if c == '"' {
			break
		}
		if c == '\\' {
			end += 2
		} else if c >= 0x20 {
			end++
		} else {
			p.i = end
			p.fail() // a control character
		}
	}
	out := make([]byte, 0, end-p.i)
	for p.i < end {
		c := p.s[p.i]
		p.i++
		if c != '\\' {
			out = append(out, c)
			continue
		}
		e := p.s[p.i]
		p.i++
		switch e {
		case '"', '\\', '/':
			out = append(out, e)
		case 'b':
			out = append(out, '\b')
		case 'f':
			out = append(out, '\f')
		case 'n':
			out = append(out, '\n')
		case 'r':
			out = append(out, '\r')
		case 't':
			out = append(out, '\t')
		case 'u':
			r := p.hex4()
			if r >= 0xD800 && r < 0xDC00 && p.i+1 < len(p.s) && p.s[p.i] == '\\' && p.s[p.i+1] == 'u' {
				at := p.i
				p.i += 2
				if low := p.hex4(); low >= 0xDC00 && low < 0xE000 {
					r = 0x10000 + (r-0xD800)<<10 + (low - 0xDC00)
				} else {
					p.i = at // not a pair: that escape is read on its own
				}
			}
			if r >= 0xD800 && r < 0xE000 {
				p.fail() // a lone surrogate
			}
			out = utf8.AppendRune(out, r)
		default:
			p.i--
			p.fail()
		}
	}
	p.i++
	return out
}

// hex4 reads four hexadecimal digits.
func (p *parser) hex4() rune {
	var v rune
	for range 4 {
		c := p.peek()
		switch {
		case c >= '0' && c <= '9':
			c -= '0'
		case c >= 'a' && c <= 'f':
			c -= 'a' - 10
		case c >= 'A' && c <= 'F':
			c -= 'A' - 10
		default:
			p.fail()
		}
		v = v<<4 | rune(c)
		p.i++
	}
	return v
}

// number reads -?(0|[1-9][0-9]*)(.[0-9]+)?([eE][+-]?[0-9]+)?: without '.', 'e' or 'E', an int64
// accumulated digit by digit; else a float64, converted by the standard library.
func (p *parser) number() node {
	start := p.i
	negative := p.peek() == '-'
	if negative {
		p.i++
	}
	var v int64 // built negative, so that math.MinInt64 fits
	overflow := false
	switch c := p.peek(); {
	case c == '0':
		p.i++
	case c >= '1' && c <= '9':
		for ; c >= '0' && c <= '9'; c = p.peek() {
			d := int64(c - '0')
			if v < math.MinInt64/10 || v*10 < math.MinInt64+d {
				overflow = true // an error only if the number is an integer
			} else {
				v = v*10 - d
			}
			p.i++
		}
	default:
		return p.fail()
	}
	isReal := false
	if p.peek() == '.' {
		isReal = true
		p.i++
		p.digits()
	}
	if c := p.peek(); c == 'e' || c == 'E' {
		isReal = true
		p.i++
		if c := p.peek(); c == '+' || c == '-' {
			p.i++
		}
		p.digits()
	}
	if isReal {
		// The syntax is checked: the only error left is a value beyond float64, read as ±Inf as
		// the other languages read it.
		f, _ := strconv.ParseFloat(string(p.s[start:p.i]), 64)
		return &realNode{f}
	}
	if overflow || !negative && v == math.MinInt64 {
		return p.fail() // beyond int64
	}
	if !negative {
		v = -v
	}
	return &integerNode{v}
}

// digits reads one digit or more.
func (p *parser) digits() {
	if c := p.peek(); c < '0' || c > '9' {
		p.fail()
	}
	for c := p.peek(); c >= '0' && c <= '9'; c = p.peek() {
		p.i++
	}
}

func (p *parser) literal(word string, n node) node {
	if len(p.s)-p.i < len(word) || string(p.s[p.i:p.i+len(word)]) != word {
		p.fail()
	}
	p.i += len(word)
	return n
}

func parse(text []byte) node {
	p := parser{s: text}
	root := p.value()
	p.ws()
	if p.i != len(text) {
		p.fail()
	}
	return root
}

// ---- The walk ----

type counters struct {
	objects, arrays, strings, stringBytes, trues uint64
	integers, quarters                           int64
}

func (c *counters) visit(n node) {
	switch n := n.(type) {
	case *objectNode:
		c.objects++
		for _, m := range n.members {
			c.stringBytes += uint64(len(m.key))
			c.visit(m.value)
		}
	case *arrayNode:
		c.arrays++
		for _, v := range n.items {
			c.visit(v)
		}
	case *stringNode:
		c.strings++
		c.stringBytes += uint64(len(n.bytes))
	case *integerNode:
		c.integers += n.value
	case *realNode:
		c.quarters += int64(n.value * 4) // the conversion truncates toward zero
	case *trueNode:
		c.trues++
	}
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
	text := document(n)
	var c counters
	for range 10 {
		tree := parse(text)
		c.visit(tree)
	}
	fmt.Printf("bytes=%d objects=%d arrays=%d strings=%d stringBytes=%d trues=%d integers=%d quarters=%d\n",
		10*len(text), // the bytes of the 10 analyses
		c.objects, c.arrays, c.strings, c.stringBytes, c.trues, c.integers, c.quarters)
}
