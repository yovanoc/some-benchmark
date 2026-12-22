// pidigits, optimized table (see SPEC.md, section 5.4): the program of the single-thread table, since no
// feature of the optimized table applies to this sequential computation; as there (see
// single/README.md): the spigot of Gibbons (num, acc, den), one term per step and one digit test
// with two divisions, with the multiprecision arithmetic written here: magnitudes in 32-bit limbs
// (base 2^32, least significant first) in a growable array plus a sign for acc, 64-bit intermediate
// products, schoolbook operations, Knuth's algorithm D for the long division.
package main

import (
	"bufio"
	"math/bits"
	"os"
	"strconv"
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

// sub sets x = x - y, x >= y.
func (x *Big) sub(y *Big) {
	yn := len(y.d)
	var borrow uint64
	for i := range x.d {
		t := uint64(x.d[i]) - borrow
		if i < yn {
			t -= uint64(y.d[i])
		}
		x.d[i] = uint32(t)
		borrow = t >> 63
	}
	x.trim()
}

// rsub sets x = y - x, y >= x.
func (x *Big) rsub(y *Big) {
	xn := len(x.d)
	x.resize(len(y.d))
	var borrow uint64
	for i := range y.d {
		t := uint64(y.d[i]) - borrow
		if i < xn {
			t -= uint64(x.d[i])
		}
		x.d[i] = uint32(t)
		borrow = t >> 63
	}
	x.trim()
}

// addSigned sets (x, *xneg) = (x, *xneg) + (y, yneg), magnitudes and signs.
func (x *Big) addSigned(xneg *bool, y *Big, yneg bool) {
	if *xneg == yneg {
		x.add(y)
	} else if cmp(x, y) >= 0 {
		x.sub(y)
	} else {
		x.rsub(y)
		*xneg = yneg
	}
	if len(x.d) == 0 {
		*xneg = false
	}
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

func main() {
	n := 27
	if len(os.Args) > 1 {
		n, _ = strconv.Atoi(os.Args[1])
	}
	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
	var num, acc, den, d3, d4, t Big
	accneg := false
	num.setSmall(1)
	acc.setSmall(0)
	den.setSmall(1)
	var line [10]byte
	i := 0
	for k := uint32(1); i < n; k++ {
		k2 := 2*k + 1
		t.mulSmall(&num, 2) // acc = (acc + 2 num) * k2
		acc.addSigned(&accneg, &t, false)
		acc.mulSmall(&acc, k2)
		den.mulSmall(&den, k2) // den = den * k2
		num.mulSmall(&num, k)  // num = num * k
		if accneg || cmp(&num, &acc) > 0 {
			continue
		}
		d3.mulSmall(&num, 3) // d3 = (3 num + acc) / den
		d3.add(&acc)
		d3.divide(&d3, &den)
		d4.mulSmall(&num, 4) // d4 = (4 num + acc) / den
		d4.add(&acc)
		d4.divide(&d4, &den)
		if cmp(&d3, &d4) != 0 {
			continue
		}
		var digit uint32
		if len(d3.d) > 0 {
			digit = d3.d[0]
		}
		line[i%10] = byte('0' + digit)
		i++
		if i%10 == 0 {
			out.Write(line[:])
			out.WriteString("\t:" + strconv.Itoa(i) + "\n")
		}
		t.mulSmall(&den, digit) // acc = (acc - digit den) * 10
		acc.addSigned(&accneg, &t, true)
		acc.mulSmall(&acc, 10)
		num.mulSmall(&num, 10) // num = num * 10
	}
	if i%10 != 0 {
		for j := i % 10; j < 10; j++ {
			line[j] = ' '
		}
		out.Write(line[:])
		out.WriteString("\t:" + strconv.Itoa(i) + "\n")
	}
}
