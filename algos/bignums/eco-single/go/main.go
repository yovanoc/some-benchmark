// bignums, eco-single (SPEC.md, annex A.1): four computations on the big.Int of math/big, the
// standard library of Go, each converted to decimal text by the library: 6000! (f = f * k for
// k = 2..6000), fib(100000) ((a, b) = (b, a + b)), sqrt(2) to 1000 decimals (s = 2 * 10^2000,
// x = 14 * 10^999, twelve Newton steps x = (x + s / x) / 2) and e to 1000 decimals
// (term = 10^1010, e = term, then term = term / k and e = e + term for k = 1..459, and
// e = e / 10^10). The four run r times on one thread; the lines of the last round are printed,
// then the total length of the 4r decimal texts.
package main

import (
	"fmt"
	"math/big"
	"os"
	"strconv"
)

func pow10(n int64) *big.Int {
	return new(big.Int).Exp(big.NewInt(10), big.NewInt(n), nil)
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
	f := big.NewInt(1)
	for k := int64(2); k <= 6000; k++ {
		f.Mul(f, big.NewInt(k))
	}
	t := f.String()
	sum := 0
	for i := 0; i < len(t); i++ {
		sum += int(t[i] - '0')
	}
	return line{fmt.Sprintf("6000!: %d digits, sum %d", len(t), sum), len(t)}
}

func fibonacci() line {
	a, b := big.NewInt(0), big.NewInt(1)
	for range 100_000 {
		a.Add(a, b) // (a, b) = (b, a + b), the idiom of the math/big example
		a, b = b, a
	}
	t := a.String()
	return line{fmt.Sprintf("fib(100000): %d digits, last %s", len(t), t[len(t)-20:]), len(t)}
}

func sqrt2() line {
	s := new(big.Int).Mul(pow10(2000), big.NewInt(2))
	x := new(big.Int).Mul(pow10(999), big.NewInt(14))
	q, two := new(big.Int), big.NewInt(2)
	for range 12 {
		q.Quo(s, x) // Quo truncates
		x.Add(x, q)
		x.Quo(x, two)
	}
	t := x.String()
	return line{decimals("sqrt(2)", t), len(t)}
}

func euler() line {
	term := pow10(1010)
	e := new(big.Int).Set(term)
	for k := int64(1); k <= 459; k++ {
		term.Quo(term, big.NewInt(k))
		e.Add(e, term)
	}
	e.Quo(e, pow10(10))
	t := e.String()
	return line{decimals("e", t), len(t)}
}

func main() {
	r := 1
	if len(os.Args) > 1 {
		if v, err := strconv.Atoi(os.Args[1]); err == nil {
			r = v
		}
	}
	var last [4]line
	digits := 0
	for range r {
		last = [4]line{factorial(), fibonacci(), sqrt2(), euler()}
		for _, l := range last {
			digits += l.digits
		}
	}
	for _, l := range last {
		fmt.Println(l.text)
	}
	fmt.Printf("digits: %d\n", digits)
}
