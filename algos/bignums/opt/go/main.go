// bignums, opt (SPEC.md, §5.4 and annex A.1): the single program (go-single), plus family 1
// (goroutines, free split). The rounds run one after the other; inside a round, its four
// independent computations are taken one by one, longest first, from an atomic counter by
// min(BENCH_CPU, 4) goroutines (the calling one included), each with its own integers. No other
// family is used: the limbs are already a slice of uint32 values (family 3), Go can only forbid
// inlining (family 4), and the few arrays a round allocates weigh little next to its limb loops
// (family 7, sync.Pool).
// The computations, on multiprecision naturals, each converted to decimal text: 6000! (f = f * k for
// k = 2..6000), fib(100000) (a = a + b, then a and b swapped), sqrt(2) to 1000 decimals
// (s = 2 * 10^2000, x = 14 * 10^999, twelve Newton steps x = (x + s / x) / 2) and e to 1000
// decimals (term = 10^1010, e = term, then term = term / k and e = e + term for k = 1..459, and
// e = e / 10^10). The four run r times; the lines of the last round are printed, then the total
// length of the 4r decimal texts.
// The arithmetic is written here: 32-bit limbs in base 2^32, least significant first, no leading
// zero limb, in a slice that at least doubles when it lacks room; 64-bit intermediate products and
// carries; one-pass addition, and multiplication and division by a one-limb number; Knuth's
// algorithm D for the long division; decimal text by repeated division of a copy by 10^9.
package main

import (
	"fmt"
	"math/bits"
	"os"
	"runtime"
	"strconv"
	"sync"
	"sync/atomic"
)

// Big is a natural number: limbs least significant first, no leading zero limb, empty for zero.
type Big struct{ d []uint32 }

func small(v uint32) *Big {
	x := &Big{d: []uint32{v}}
	x.trim()
	return x
}

func (x *Big) clone() *Big {
	return &Big{d: append([]uint32(nil), x.d...)}
}

func (x *Big) trim() {
	n := len(x.d)
	for n > 0 && x.d[n-1] == 0 {
		n--
	}
	x.d = x.d[:n]
}

// grow sets the length to n >= len(x.d), the new limbs zero; the array at least doubles when it
// lacks room (append grows large slices by less).
func (x *Big) grow(n int) {
	if n > cap(x.d) {
		d := make([]uint32, len(x.d), max(n, 2*cap(x.d)))
		copy(d, x.d)
		x.d = d
	}
	old := len(x.d)
	x.d = x.d[:n]
	clear(x.d[old:])
}

func (x *Big) push(v uint32) {
	x.grow(len(x.d) + 1)
	x.d[len(x.d)-1] = v
}

// add sets x = x + y: one pass, carry propagated.
func (x *Big) add(y *Big) {
	if len(x.d) < len(y.d) {
		x.grow(len(y.d))
	}
	low, high := x.d[:len(y.d)], x.d[len(y.d):]
	var carry uint64
	for i, v := range y.d {
		s := uint64(low[i]) + uint64(v) + carry
		low[i] = uint32(s)
		carry = s >> 32
	}
	for i, v := range high {
		s := uint64(v) + carry
		high[i] = uint32(s)
		carry = s >> 32
	}
	if carry != 0 {
		x.push(uint32(carry))
	}
}

// mulSmall sets x = x * m: one pass, 64-bit carry.
func (x *Big) mulSmall(m uint32) {
	var carry uint64
	for i, v := range x.d {
		p := uint64(v)*uint64(m) + carry
		x.d[i] = uint32(p)
		carry = p >> 32
	}
	if carry != 0 {
		x.push(uint32(carry))
	}
	x.trim() // m = 0
}

// divSmall sets x = x / m and returns x % m: one pass from the most significant limb.
func (x *Big) divSmall(m uint32) uint32 {
	var rem uint64
	for i := len(x.d) - 1; i >= 0; i-- {
		cur := rem<<32 | uint64(x.d[i])
		x.d[i] = uint32(cur / uint64(m))
		rem = cur % uint64(m)
	}
	x.trim()
	return uint32(rem)
}

// cmp compares the numbers of limbs, then the limbs from the most significant.
func cmp(a, b *Big) int {
	if len(a.d) != len(b.d) {
		if len(a.d) < len(b.d) {
			return -1
		}
		return 1
	}
	for i := len(a.d) - 1; i >= 0; i-- {
		if a.d[i] != b.d[i] {
			if a.d[i] < b.d[i] {
				return -1
			}
			return 1
		}
	}
	return 0
}

// divide returns a / b, truncated: Knuth's algorithm D (TAOCP vol. 2, 4.3.1) in base 2^32, on
// copies of a and b shifted left until the top bit of b is set; a one-limb divisor goes through
// divSmall.
func divide(a, b *Big) *Big {
	if len(b.d) == 1 {
		q := a.clone()
		q.divSmall(b.d[0])
		return q
	}
	if cmp(a, b) < 0 {
		return &Big{}
	}
	m, n := len(a.d), len(b.d)
	s := uint(bits.LeadingZeros32(b.d[n-1])) // a uint32 shifted by 32 (s = 0) is 0 in Go
	vn := make([]uint32, n)
	for i := n - 1; i > 0; i-- {
		vn[i] = b.d[i]<<s | b.d[i-1]>>(32-s)
	}
	vn[0] = b.d[0] << s
	un := make([]uint32, m+1)
	un[m] = a.d[m-1] >> (32 - s)
	for i := m - 1; i > 0; i-- {
		un[i] = a.d[i]<<s | a.d[i-1]>>(32-s)
	}
	un[0] = a.d[0] << s
	q := &Big{d: make([]uint32, m-n+1)}
	vtop, vnext := uint64(vn[n-1]), uint64(vn[n-2])
	for j := m - n; j >= 0; j-- {
		// Estimate from the two top limbs, corrected by the next limb of the divisor.
		top := uint64(un[j+n])<<32 | uint64(un[j+n-1])
		qhat, rhat := top/vtop, top%vtop
		for qhat>>32 != 0 || qhat*vnext > (rhat<<32|uint64(un[j+n-2])) {
			qhat--
			rhat += vtop
			if rhat>>32 != 0 {
				break
			}
		}
		// un[j..j+n] -= qhat * vn
		u := un[j : j+n+1]
		var carry, borrow uint64
		for i, v := range vn {
			p := qhat*uint64(v) + carry
			carry = p >> 32
			t := uint64(u[i]) - uint64(uint32(p)) - borrow
			u[i] = uint32(t)
			borrow = t >> 63
		}
		t := uint64(u[n]) - carry - borrow
		u[n] = uint32(t)
		if t>>63 != 0 {
			// qhat was one too large: add the divisor back.
			qhat--
			var carry uint64
			for i, v := range vn {
				sum := uint64(u[i]) + uint64(v) + carry
				u[i] = uint32(sum)
				carry = sum >> 32
			}
			u[n] += uint32(carry)
		}
		q.d[j] = uint32(qhat)
	}
	q.trim()
	return q
}

// text is the decimal text of x: repeated division of a copy by 10^9, the chunks written from the
// last one, on 9 digits padded with zeros except the first.
func text(x *Big) string {
	t := x.clone()
	var chunks []uint32
	for len(t.d) > 0 {
		chunks = append(chunks, t.divSmall(1_000_000_000))
	}
	if len(chunks) == 0 {
		return "0"
	}
	k := len(chunks) - 1
	s := strconv.AppendUint(make([]byte, 0, 9*len(chunks)), uint64(chunks[k]), 10)
	var digits [9]byte
	for k--; k >= 0; k-- {
		c := strconv.AppendUint(digits[:0], uint64(chunks[k]), 10)
		s = append(s, "000000000"[len(c):]...)
		s = append(s, c...)
	}
	return string(s)
}

// power10 is 10^n: 1 multiplied n times by 10.
func power10(n int) *Big {
	x := small(1)
	for range n {
		x.mulSmall(10)
	}
	return x
}

func decimals(name, t string) string {
	return name + ": " + t[:1] + "." + t[1:11] + " ... " + t[len(t)-20:]
}

// line is the output line of a computation and the length of its decimal text.
type line struct {
	text   string
	digits int
}

func factorial() line {
	f := small(1)
	for k := uint32(2); k <= 6000; k++ {
		f.mulSmall(k)
	}
	t := text(f)
	sum := 0
	for i := 0; i < len(t); i++ {
		sum += int(t[i] - '0')
	}
	return line{fmt.Sprintf("6000!: %d digits, sum %d", len(t), sum), len(t)}
}

func fibonacci() line {
	a, b := small(0), small(1)
	for range 100_000 {
		a.add(b)
		a, b = b, a
	}
	t := text(a)
	return line{fmt.Sprintf("fib(100000): %d digits, last %s", len(t), t[len(t)-20:]), len(t)}
}

func sqrt2() line {
	s := power10(2000)
	s.mulSmall(2)
	x := power10(999)
	x.mulSmall(14)
	for range 12 {
		q := divide(s, x)
		x.add(q)
		x.divSmall(2)
	}
	t := text(x)
	return line{decimals("sqrt(2)", t), len(t)}
}

func euler() line {
	term := power10(1010)
	e := term.clone()
	for k := uint32(1); k <= 459; k++ {
		term.divSmall(k)
		e.add(term)
	}
	e = divide(e, power10(10))
	t := text(e)
	return line{decimals("e", t), len(t)}
}

// tasks are the four computations of a round, longest first, each with the index of its line.
var tasks = [4]struct {
	index int
	run   func() line
}{{1, fibonacci}, {0, factorial}, {2, sqrt2}, {3, euler}}

// round runs one round: its four independent computations taken one by one from an atomic counter
// by `workers` goroutines, the calling one included.
func round(workers int) [4]line {
	var lines [4]line
	var next atomic.Int32
	work := func() {
		for i := int(next.Add(1)) - 1; i < len(tasks); i = int(next.Add(1)) - 1 {
			lines[tasks[i].index] = tasks[i].run()
		}
	}
	var wg sync.WaitGroup
	for range workers - 1 {
		wg.Go(work)
	}
	work()
	wg.Wait()
	return lines
}

func threads() int {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return t
	}
	return runtime.NumCPU()
}

func main() {
	r := 1
	if len(os.Args) > 1 {
		if v, err := strconv.Atoi(os.Args[1]); err == nil {
			r = v
		}
	}
	workers := min(threads(), len(tasks))
	var last [4]line
	digits := 0
	for range r {
		last = round(workers)
		for _, l := range last {
			digits += l.digits
		}
	}
	for _, l := range last {
		fmt.Println(l.text)
	}
	fmt.Printf("digits: %d\n", digits)
}
