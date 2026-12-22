// jsonparse, optimized table (see SPEC.md, section 5.4): the single-thread algorithm (single/README.md), with
// the 10 parse-and-walk rounds taken one by one from an atomic counter by BENCH_CPU goroutines (at
// most 10); each round parses its own tree (one allocation per node), walks it and drops it; the
// totals of round 9 are printed.
package main

import (
	"fmt"
	"os"
	"runtime"
	"strconv"
	"sync"
	"sync/atomic"
	"unicode/utf8"
)

// ---- Writing the document ----

type gen struct{ state uint64 }

func (g *gen) next() uint64 {
	g.state = g.state*6364136223846793005 + 1442695040888963407
	return g.state >> 33
}

// putStr appends a JSON string: quotes, \" \\ and control characters escaped.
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

func record(b []byte, g *gen, i uint64) []byte {
	b = append(b, `{"active":`...)
	b = strconv.AppendBool(b, g.next()%2 == 0)
	b = append(b, `,"big":`...)
	b = strconv.AppendInt(b, int64(g.next()%1000000007)*1000, 10)
	b = append(b, `,"id":`...)
	b = strconv.AppendInt(b, int64(i), 10)
	b = append(b, `,"name":`...)
	b = putStr(b, "user-"+strconv.FormatUint(g.next()%1000000, 10))
	b = append(b, `,"nested":{"depth":{"value":`...)
	b = strconv.AppendInt(b, int64(i%1000), 10)
	b = append(b, `}},"note":`...)
	if i%16 == 0 {
		b = putStr(b, "line\n\"quoted\"\\end")
	} else {
		b = putStr(b, "note "+strconv.FormatUint(i, 10))
	}
	b = append(b, `,"scores":[`...)
	for k := 0; k < 4; k++ {
		if k > 0 {
			b = append(b, ',')
		}
		// 'f', -1: the shortest form, here an exact quarter without trailing zeros.
		b = strconv.AppendFloat(b, float64(2*(g.next()%200000)+1)/4.0, 'f', -1, 64)
	}
	b = append(b, `],"tags":[`...)
	count := g.next() % 4
	for k := uint64(0); k < count; k++ {
		if k > 0 {
			b = append(b, ',')
		}
		b = putStr(b, "t"+strconv.FormatUint(g.next()%50, 10))
	}
	return append(b, `]}`...)
}

func build(n uint64) []byte {
	g := gen{42}
	b := append([]byte(`{"count":`), strconv.FormatUint(n, 10)...)
	b = append(b, `,"records":[`...)
	for i := uint64(0); i < n; i++ {
		if i > 0 {
			b = append(b, ',')
		}
		b = record(b, &g, i)
	}
	return append(b, `]}`...)
}

// ---- The tree and its parser ----

type node interface{}

type member struct {
	key   []byte
	value node
}

type (
	objectNode  struct{ members []member } // members in text order
	arrayNode   struct{ items []node }
	stringNode  struct{ bytes []byte } // decoded UTF-8
	integerNode struct{ value int64 }
	realNode    struct{ value float64 }
	trueNode    struct{ _ byte } // one byte, so that each literal is its own allocation
	falseNode   struct{ _ byte }
	nullNode    struct{ _ byte }
)

type parser struct {
	s []byte
	i int
}

func (p *parser) fail() {
	panic(fmt.Sprintf("invalid JSON at byte %d", p.i))
}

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

func (p *parser) hex4() rune {
	if p.i+4 > len(p.s) {
		p.fail()
	}
	v, err := strconv.ParseUint(string(p.s[p.i:p.i+4]), 16, 16)
	if err != nil {
		p.fail()
	}
	p.i += 4
	return rune(v)
}

// str decodes the string after its opening quote into a new buffer; ends after the closing quote.
func (p *parser) str() []byte {
	end := p.i
	for {
		if end >= len(p.s) {
			p.fail()
		}
		if p.s[end] == '"' {
			break
		}
		if p.s[end] == '\\' {
			end += 2
		} else {
			end++
		}
	}
	out := make([]byte, 0, end-p.i) // decoded never longer than raw
	for p.s[p.i] != '"' {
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
			c := p.hex4()
			if c >= 0xD800 && c < 0xDC00 && p.i+1 < len(p.s) && p.s[p.i] == '\\' && p.s[p.i+1] == 'u' {
				save := p.i
				p.i += 2
				if lo := p.hex4(); lo >= 0xDC00 && lo < 0xE000 {
					c = 0x10000 + (c-0xD800)<<10 + (lo - 0xDC00)
				} else {
					p.i = save
				}
			}
			out = utf8.AppendRune(out, c) // a lone surrogate becomes U+FFFD
		default:
			p.fail()
		}
	}
	p.i++
	return out
}

func (p *parser) literal(word string) {
	if len(p.s)-p.i < len(word) || string(p.s[p.i:p.i+len(word)]) != word {
		p.fail()
	}
	p.i += len(word)
}

func (p *parser) value() node {
	p.ws()
	switch p.peek() {
	case '{':
		p.i++
		o := &objectNode{}
		p.ws()
		if p.peek() == '}' {
			p.i++
			return o
		}
		for {
			p.ws()
			p.expect('"')
			key := p.str()
			p.ws()
			p.expect(':')
			o.members = append(o.members, member{key, p.value()})
			p.ws()
			if p.peek() == ',' {
				p.i++
				continue
			}
			p.expect('}')
			return o
		}
	case '[':
		p.i++
		a := &arrayNode{}
		p.ws()
		if p.peek() == ']' {
			p.i++
			return a
		}
		for {
			a.items = append(a.items, p.value())
			p.ws()
			if p.peek() == ',' {
				p.i++
				continue
			}
			p.expect(']')
			return a
		}
	case '"':
		p.i++
		return &stringNode{p.str()}
	case 't':
		p.literal("true")
		return &trueNode{}
	case 'f':
		p.literal("false")
		return &falseNode{}
	case 'n':
		p.literal("null")
		return &nullNode{}
	}
	start := p.i
	neg := p.peek() == '-'
	if neg {
		p.i++
	}
	if c := p.peek(); c < '0' || c > '9' {
		p.fail()
	}
	var v uint64 // shortcut: no overflow check, the document stays far below 2^63
	for c := p.peek(); c >= '0' && c <= '9'; c = p.peek() {
		v = v*10 + uint64(c-'0')
		p.i++
	}
	if c := p.peek(); c == '.' || c == 'e' || c == 'E' {
	scan:
		for {
			switch p.peek() {
			case '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '.', 'e', 'E', '+', '-':
				p.i++
			default:
				break scan
			}
		}
		r, err := strconv.ParseFloat(string(p.s[start:p.i]), 64)
		if err != nil {
			p.fail()
		}
		return &realNode{r}
	}
	if neg {
		return &integerNode{-int64(v)}
	}
	return &integerNode{int64(v)}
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

type walk struct {
	objects, arrays, strings, stringBytes, trues uint64
	integers, quarters                           int64
}

func (w *walk) visit(n node) {
	switch v := n.(type) {
	case *objectNode:
		w.objects++
		for _, m := range v.members {
			w.stringBytes += uint64(len(m.key))
			w.visit(m.value)
		}
	case *arrayNode:
		w.arrays++
		for _, e := range v.items {
			w.visit(e)
		}
	case *stringNode:
		w.strings++
		w.stringBytes += uint64(len(v.bytes))
	case *integerNode:
		w.integers += v.value
	case *realNode:
		w.quarters += int64(v.value * 4.0)
	case *trueNode:
		w.trues++
	}
}

// threads is BENCH_CPU when it holds a positive number, else the processors available.
func threads() int {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return t
	}
	return runtime.NumCPU()
}

const rounds = 10

func main() {
	n := uint64(1000)
	if len(os.Args) > 1 {
		n, _ = strconv.ParseUint(os.Args[1], 10, 64)
	}
	text := build(n)
	var walks [rounds]walk
	var next atomic.Int64
	var wg sync.WaitGroup
	for range min(threads(), rounds) {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for round := next.Add(1) - 1; round < rounds; round = next.Add(1) - 1 {
				tree := parse(text)
				var w walk
				w.visit(tree)
				walks[round] = w
			}
		}()
	}
	wg.Wait()
	last := walks[rounds-1]
	fmt.Printf("bytes=%d objects=%d arrays=%d strings=%d stringBytes=%d trues=%d integers=%d quarters=%d\n",
		len(text), last.objects, last.arrays, last.strings, last.stringBytes, last.trues, last.integers, last.quarters)
}
