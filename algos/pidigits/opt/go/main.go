// pidigits, opt (SPEC.md, §5.4 and annex A.10): a copy of the single program (go-single), the case
// §5.4 expects for pidigits: the spigot is sequential, each term needing the previous one (see
// JOURNAL.md, opt table). The single's description follows.
//
// pidigits, single (SPEC.md, annex A.10): Gibbons' spigot on multiprecision integers. For each term
// k: acc = (acc + 2 * num) * (2k + 1), den = den * (2k + 1), num = num * k; when num <= acc, two
// long divisions d3 = (3 * num + acc) / den and d4 = (4 * num + acc) / den; when they agree, d3 is
// the next digit, printed (10 a line, then a tab and the count) and taken out:
// acc = (acc - d3 * den) * 10, num = num * 10.
// The arithmetic is written here: magnitudes in 32-bit limbs in base 2^32, least significant first,
// no leading zero limb, in a slice that at least doubles when it runs out of room, plus a sign that
// only acc uses; the six numbers acc, num, den, t, d3 and d4 are created once and every operation
// writes its result into the slice of its variable; 64-bit intermediate products and carries;
// one-pass addition and subtraction, multiplication by a one-limb number; Knuth's algorithm D for
// the long division, whose normalized copies are the only slices allocated in the loop.
package main

import (
	"bufio"
	"fmt"
	"math/bits"
	"os"
	"strconv"
)

// Big is an integer: its magnitude d, least significant limb first, with no leading zero limb
// (empty for zero), and a sign (zero is positive).
type Big struct {
	d   []uint32
	neg bool
}

func small(v uint32) *Big {
	x := &Big{d: []uint32{v}}
	x.trim()
	return x
}

func (x *Big) trim() {
	n := len(x.d)
	for n > 0 && x.d[n-1] == 0 {
		n--
	}
	x.d = x.d[:n]
}

// resize sets the length to n limbs, the first ones kept and the new ones zero. The slice at least
// doubles when it runs out of room: append grows large slices by less.
func (x *Big) resize(n int) {
	l := len(x.d)
	if n > cap(x.d) {
		d := make([]uint32, n, max(n, 2*cap(x.d)))
		copy(d, x.d)
		x.d = d
		return
	}
	x.d = x.d[:n]
	if n > l {
		clear(x.d[l:])
	}
}

func (x *Big) push(v uint32) {
	x.resize(len(x.d) + 1)
	x.d[len(x.d)-1] = v
}

// addAbs sets |x| = |x| + |y|: one pass, carry propagated.
func (x *Big) addAbs(y []uint32) {
	if len(x.d) < len(y) {
		x.resize(len(y))
	}
	low, high := x.d[:len(y)], x.d[len(y):]
	var carry uint64
	for i, v := range y {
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

// subAbs sets |x| = |x| - |y|, |x| >= |y|: one pass, borrow propagated.
func (x *Big) subAbs(y []uint32) {
	low, high := x.d[:len(y)], x.d[len(y):]
	var borrow uint64
	for i, v := range y {
		t := uint64(low[i]) - uint64(v) - borrow
		low[i] = uint32(t)
		borrow = t >> 63
	}
	for i, v := range high {
		t := uint64(v) - borrow
		high[i] = uint32(t)
		borrow = t >> 63
	}
	x.trim()
}

// rsubAbs sets |x| = |y| - |x|, |y| >= |x|: one pass, borrow propagated.
func (x *Big) rsubAbs(y []uint32) {
	x.resize(len(y))
	d := x.d
	var borrow uint64
	for i, v := range y {
		t := uint64(v) - uint64(d[i]) - borrow
		d[i] = uint32(t)
		borrow = t >> 63
	}
	x.trim()
}

// addSigned sets x = x + y (yneg false) or x - y (yneg true), y >= 0: equal signs add the
// magnitudes, else the smaller magnitude is subtracted from the larger, which gives its sign.
func (x *Big) addSigned(y []uint32, yneg bool) {
	if x.neg == yneg {
		x.addAbs(y)
	} else if cmpAbs(x.d, y) >= 0 {
		x.subAbs(y)
	} else {
		x.rsubAbs(y)
		x.neg = yneg
	}
	if len(x.d) == 0 {
		x.neg = false
	}
}

// mulFrom sets x = a * m, a >= 0: one pass, 64-bit carry.
func (x *Big) mulFrom(a *Big, m uint32) {
	x.resize(len(a.d))
	d := x.d
	var carry uint64
	for i, v := range a.d {
		p := uint64(v)*uint64(m) + carry
		d[i] = uint32(p)
		carry = p >> 32
	}
	if carry != 0 {
		x.push(uint32(carry))
	}
	x.trim() // m = 0
}

// mulSmall sets x = x * m: one pass, 64-bit carry; the sign stays.
func (x *Big) mulSmall(m uint32) {
	d := x.d
	var carry uint64
	for i, v := range d {
		p := uint64(v)*uint64(m) + carry
		d[i] = uint32(p)
		carry = p >> 32
	}
	if carry != 0 {
		x.push(uint32(carry))
	}
	x.trim() // m = 0
}

// divSmall sets x = x / m, x >= 0: one pass from the most significant limb.
func (x *Big) divSmall(m uint32) {
	d := x.d
	var rem uint64
	for i := len(d) - 1; i >= 0; i-- {
		cur := rem<<32 | uint64(d[i])
		d[i] = uint32(cur / uint64(m))
		rem = cur % uint64(m)
	}
	x.trim()
}

// div sets x = x / b, x >= 0 and b > 0, truncated: 0 if x < b, divSmall if b has one limb, else
// Knuth's algorithm D (TAOCP vol. 2, 4.3.1) in base 2^32 on copies of x and b shifted left until
// the top bit of b is set, the quotient written into x's slice.
func (x *Big) div(b *Big) {
	if cmp(x, b) < 0 {
		x.d = x.d[:0]
		return
	}
	if len(b.d) == 1 {
		x.divSmall(b.d[0])
		return
	}
	a, v := x.d, b.d
	m, n := len(a), len(v)
	s := uint(bits.LeadingZeros32(v[n-1]))
	// A uint32 shifted right by 32 (s = 0) is 0 in Go.
	vn := make([]uint32, n)
	for i := n - 1; i > 0; i-- {
		vn[i] = v[i]<<s | v[i-1]>>(32-s)
	}
	vn[0] = v[0] << s
	un := make([]uint32, m+1)
	un[m] = a[m-1] >> (32 - s)
	for i := m - 1; i > 0; i-- {
		un[i] = a[i]<<s | a[i-1]>>(32-s)
	}
	un[0] = a[0] << s
	q := a[:m-n+1] // every quotient limb is written below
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
		for i, w := range vn {
			p := qhat*uint64(w) + carry
			carry = p >> 32
			t := uint64(u[i]) - uint64(uint32(p)) - borrow
			u[i] = uint32(t)
			borrow = t >> 63
		}
		last := uint64(u[n]) - carry - borrow
		u[n] = uint32(last)
		if last>>63 != 0 {
			// qhat was one too large: add the divisor back.
			qhat--
			carry = 0
			for i, w := range vn {
				sum := uint64(u[i]) + uint64(w) + carry
				u[i] = uint32(sum)
				carry = sum >> 32
			}
			u[n] += uint32(carry)
		}
		q[j] = uint32(qhat)
	}
	x.d = q
	x.trim()
}

// cmpAbs compares magnitudes: number of limbs, then limbs from the most significant.
func cmpAbs(a, b []uint32) int {
	if len(a) != len(b) {
		if len(a) < len(b) {
			return -1
		}
		return 1
	}
	for i := len(a) - 1; i >= 0; i-- {
		if a[i] != b[i] {
			if a[i] < b[i] {
				return -1
			}
			return 1
		}
	}
	return 0
}

// cmp compares signs, then magnitudes.
func cmp(a, b *Big) int {
	if a.neg != b.neg {
		if a.neg {
			return -1
		}
		return 1
	}
	if a.neg {
		return cmpAbs(b.d, a.d)
	}
	return cmpAbs(a.d, b.d)
}

func main() {
	n := 27 // first argument, 27 if absent
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			panic(err)
		}
	}
	out := bufio.NewWriter(os.Stdout)
	num, acc, den := small(1), small(0), small(1)
	t, d3, d4 := small(0), small(0), small(0)
	var k uint32
	i := 0
	for i < n {
		k++
		k2 := 2*k + 1
		t.mulFrom(num, 2) // acc = (acc + 2 * num) * k2
		acc.addSigned(t.d, false)
		acc.mulSmall(k2)
		den.mulSmall(k2)
		num.mulSmall(k)
		if cmp(num, acc) > 0 { // true too when acc < 0
			continue
		}
		d3.mulFrom(num, 3) // d3 = (3 * num + acc) / den, acc >= num > 0 here
		d3.addAbs(acc.d)
		d3.div(den)
		d4.mulFrom(num, 4) // d4 = (4 * num + acc) / den
		d4.addAbs(acc.d)
		d4.div(den)
		if cmp(d3, d4) != 0 {
			continue
		}
		var digit uint32
		if len(d3.d) > 0 {
			digit = d3.d[0]
		}
		out.WriteByte('0' + byte(digit))
		i++
		if i%10 == 0 {
			fmt.Fprintf(out, "\t:%d\n", i)
		}
		t.mulFrom(den, digit) // acc = (acc - d3 * den) * 10
		acc.addSigned(t.d, true)
		acc.mulSmall(10)
		num.mulSmall(10)
	}
	if i%10 != 0 { // pad the last line to 10 characters
		fmt.Fprintf(out, "%*s\t:%d\n", 10-i%10, "", i)
	}
	if err := out.Flush(); err != nil {
		panic(err)
	}
}
