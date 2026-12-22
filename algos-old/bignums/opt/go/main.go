// bignums, optimized table (see SPEC.md, section 5.4): the single-thread algorithm, with the 4r
// computations (four per round, every round independent) taken one by one from an atomic counter by
// BENCH_CPU goroutines; the lines of the last round are printed. As in the single-thread table (see
// single/README.md): 6000!, fib(100000), sqrt(2) and e to 1000 decimals on multiprecision integers
// (Newton and a fixed-point series), each converted to decimal text, the whole repeated r times,
// with the multiprecision arithmetic written here: magnitudes in 32-bit limbs (base 2^32, least
// significant first) in a growable array, 64-bit intermediate products, schoolbook operations,
// Knuth's algorithm D for the long division, decimal text by repeated division by 10^9.
package main

import (
	"fmt"
	"math/bits"
	"os"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
)

// Big is a natural number: d least significant limb first, no leading zero limb, empty for zero.
type Big struct{ d []uint32 }

// resize sets the length to n limbs, growing the capacity at least twofold, keeping the limbs.
func (x *Big) resize(n int) {
	if n > cap(x.d) {
		c := 2 * cap(x.d)
		if c < n {
			c = n
		}
		d := make([]uint32, len(x.d), c)
		copy(d, x.d)
		x.d = d
	}
	x.d = x.d[:n]
}

func (x *Big) trim() {
	n := len(x.d)
	for n > 0 && x.d[n-1] == 0 {
		n--
	}
	x.d = x.d[:n]
}

func (x *Big) setSmall(v uint32) {
	x.resize(1)
	x.d[0] = v
	x.trim()
}

func (x *Big) set(y *Big) {
	x.resize(len(y.d))
	copy(x.d, y.d)
}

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

// add sets x = x + y.
func (x *Big) add(y *Big) {
	xn, yn := len(x.d), len(y.d)
	n := max(xn, yn)
	x.resize(n + 1)
	var carry uint64
	for i := 0; i < n; i++ {
		s := carry
		if i < xn {
			s += uint64(x.d[i])
		}
		if i < yn {
			s += uint64(y.d[i])
		}
		x.d[i] = uint32(s)
		carry = s >> 32
	}
	x.d[n] = uint32(carry)
	x.trim()
}

// mulSmall sets x = a * m (x may be a).
func (x *Big) mulSmall(a *Big, m uint32) {
	n := len(a.d)
	x.resize(n + 1)
	var carry uint64
	for i := 0; i < n; i++ {
		p := uint64(a.d[i])*uint64(m) + carry
		x.d[i] = uint32(p)
		carry = p >> 32
	}
	x.d[n] = uint32(carry)
	x.trim()
}

// divSmall sets x = x / m and returns x % m.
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

// divide sets q = a / b (truncated) by Knuth's algorithm D; q may be a, not b.
func (q *Big) divide(a, b *Big) {
	if len(b.d) == 1 {
		q.set(a)
		q.divSmall(b.d[0])
		return
	}
	if cmp(a, b) < 0 {
		q.d = q.d[:0]
		return
	}
	m, n := len(a.d), len(b.d)
	s := uint(bits.LeadingZeros32(b.d[n-1]))
	vn := make([]uint32, n)
	un := make([]uint32, m+1)
	for i := n - 1; i > 0; i-- {
		vn[i] = b.d[i]<<s | uint32(uint64(b.d[i-1])>>(32-s))
	}
	vn[0] = b.d[0] << s
	un[m] = uint32(uint64(a.d[m-1]) >> (32 - s))
	for i := m - 1; i > 0; i-- {
		un[i] = a.d[i]<<s | uint32(uint64(a.d[i-1])>>(32-s))
	}
	un[0] = a.d[0] << s
	q.resize(m - n + 1)
	vtop, vnext := uint64(vn[n-1]), uint64(vn[n-2])
	for j := m - n; j >= 0; j-- {
		num := uint64(un[j+n])<<32 | uint64(un[j+n-1])
		qhat, rhat := num/vtop, num%vtop
		for qhat>>32 != 0 || qhat*vnext > (rhat<<32|uint64(un[j+n-2])) {
			qhat--
			rhat += vtop
			if rhat>>32 != 0 {
				break
			}
		}
		var carry, borrow uint64
		for i := 0; i < n; i++ {
			p := qhat*uint64(vn[i]) + carry
			carry = p >> 32
			t := uint64(un[i+j]) - uint64(uint32(p)) - borrow
			un[i+j] = uint32(t)
			borrow = t >> 63
		}
		t := uint64(un[j+n]) - carry - borrow
		un[j+n] = uint32(t)
		if t>>63 != 0 { // qhat was one too large: add the divisor back
			qhat--
			carry = 0
			for i := 0; i < n; i++ {
				u := uint64(un[i+j]) + uint64(vn[i]) + carry
				un[i+j] = uint32(u)
				carry = u >> 32
			}
			un[j+n] += uint32(carry)
		}
		q.d[j] = uint32(qhat)
	}
	q.trim()
}

// text is the decimal text of x, by repeated division of a copy by 10^9.
func text(x *Big) string {
	var t Big
	t.set(x)
	var chunks []uint32
	for len(t.d) > 0 {
		chunks = append(chunks, t.divSmall(1000000000))
	}
	if len(chunks) == 0 {
		return "0"
	}
	var sb strings.Builder
	k := len(chunks) - 1
	sb.WriteString(strconv.FormatUint(uint64(chunks[k]), 10))
	for k--; k >= 0; k-- {
		s := strconv.FormatUint(uint64(chunks[k]), 10)
		sb.WriteString("000000000"[len(s):])
		sb.WriteString(s)
	}
	return sb.String()
}

func power10(x *Big, e int) {
	x.setSmall(1)
	for i := 0; i < e; i++ {
		x.mulSmall(x, 10)
	}
}

func decimals(name, t string) string {
	return fmt.Sprintf("%s: %c.%s ... %s", name, t[0], t[1:11], t[len(t)-20:])
}

func factorial() string {
	var f Big
	f.setSmall(1)
	for k := uint32(2); k <= 6000; k++ {
		f.mulSmall(&f, k)
	}
	t := text(&f)
	sum := 0
	for i := 0; i < len(t); i++ {
		sum += int(t[i] - '0')
	}
	return fmt.Sprintf("6000!: %d digits, sum %d", len(t), sum)
}

func fibonacci() string {
	var a, b Big
	a.setSmall(0)
	b.setSmall(1)
	for k := 0; k < 100000; k++ { // (a, b) = (b, a + b)
		a.add(&b)
		a, b = b, a
	}
	t := text(&a)
	return fmt.Sprintf("fib(100000): %d digits, last %s", len(t), t[len(t)-20:])
}

func sqrt2() string {
	var s, x, q Big
	power10(&s, 2000) // s = 2 * 10^2000
	s.mulSmall(&s, 2)
	power10(&x, 999) // x = 14 * 10^999 (1.4)
	x.mulSmall(&x, 14)
	for k := 0; k < 12; k++ { // x = (x + s / x) / 2
		q.divide(&s, &x)
		x.add(&q)
		x.divSmall(2)
	}
	return decimals("sqrt(2)", text(&x))
}

func euler() string {
	var one, term, e Big
	power10(&one, 1010) // fixed point: 1010 decimals
	term.set(&one)
	e.set(&one)
	for k := uint32(1); k < 460; k++ { // term = term / k ; e = e + term
		term.divSmall(k)
		e.add(&term)
	}
	power10(&one, 10) // keep 1000 decimals
	e.divide(&e, &one)
	return decimals("e", text(&e))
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
		r, _ = strconv.Atoi(os.Args[1])
	}
	if r < 1 {
		r = 1
	}
	rounds := make([][4]string, r)
	tasks := int64(4 * r)
	var next atomic.Int64
	var wg sync.WaitGroup
	for w := threads(); w > 0; w-- {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for j := next.Add(1) - 1; j < tasks; j = next.Add(1) - 1 {
				l := &rounds[j/4][j%4]
				switch j % 4 {
				case 0:
					*l = factorial()
				case 1:
					*l = fibonacci()
				case 2:
					*l = sqrt2()
				default:
					*l = euler()
				}
			}
		}()
	}
	wg.Wait()
	for _, l := range rounds[r-1] {
		fmt.Println(l)
	}
}
