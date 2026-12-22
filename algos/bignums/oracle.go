// Oracle of bignums: prints, byte for byte, what every bignums program must print (SPEC.md §8).
// It follows the « Algorithme » block of annexe A.1 (the same values in single and eco-single),
// with math/big doing the arithmetic; it shares no code with the programs it checks.
//
// Run from the repository root:
//
//	go run algos/bignums/oracle.go $(cat algos/bignums/args.txt) | cmp - algos/bignums/expected.txt
//	go run algos/bignums/oracle.go 20 | shasum -a 256   # against algos/bignums/expected-sha256.txt
package main

import (
	"fmt"
	"math/big"
	"os"
	"strconv"
)

func main() {
	r := 1 // first argument, 1 if absent
	if len(os.Args) > 1 {
		var err error
		if r, err = strconv.Atoi(os.Args[1]); err != nil || r < 1 {
			fmt.Fprintln(os.Stderr, "usage: go run algos/bignums/oracle.go [r >= 1]")
			os.Exit(2)
		}
	}
	var fact, fib, sqrt2, e string
	digits := 0
	for range r {
		fact, fib, sqrt2, e = factorial(), fibonacci(), squareRoot2(), euler()
		digits += len(fact) + len(fib) + len(sqrt2) + len(e)
	}
	sum := 0
	for _, c := range fact {
		sum += int(c - '0')
	}
	fmt.Printf("6000!: %d digits, sum %d\n", len(fact), sum)
	fmt.Printf("fib(100000): %d digits, last %s\n", len(fib), fib[len(fib)-20:])
	fmt.Printf("sqrt(2): %s\n", short(sqrt2))
	fmt.Printf("e: %s\n", short(e))
	fmt.Printf("digits: %d\n", digits)
}

// short gives "{t[0]}.{t[1..10]} ... {20 last digits}"; t[1..10] has both ends: 10 digits.
func short(t string) string {
	return t[:1] + "." + t[1:11] + " ... " + t[len(t)-20:]
}

func pow10(n int64) *big.Int {
	return new(big.Int).Exp(big.NewInt(10), big.NewInt(n), nil)
}

// f = 1 ; for k from 2 to 6000: f = f * k
func factorial() string {
	f := big.NewInt(1)
	for k := int64(2); k <= 6000; k++ {
		f.Mul(f, big.NewInt(k))
	}
	return f.String()
}

// a = 0 ; b = 1 ; 100000 times: (a, b) = (b, a + b)
func fibonacci() string {
	a, b := big.NewInt(0), big.NewInt(1)
	for range 100000 {
		a.Add(a, b)
		a, b = b, a
	}
	return a.String()
}

// s = 2 * 10^2000 ; x = 14 * 10^999 ; 12 times: x = (x + s / x) / 2
func squareRoot2() string {
	s := new(big.Int).Mul(big.NewInt(2), pow10(2000))
	x := new(big.Int).Mul(big.NewInt(14), pow10(999))
	q := new(big.Int)
	for range 12 {
		q.Quo(s, x) // Quo truncates, as the annex's divisions do
		x.Add(x, q).Quo(x, big.NewInt(2))
	}
	return x.String()
}

// term = 10^1010 ; e = term ; for k from 1 to 459: term = term / k ; e = e + term ; e = e / 10^10
func euler() string {
	term := pow10(1010)
	e := new(big.Int).Set(term)
	for k := int64(1); k <= 459; k++ {
		term.Quo(term, big.NewInt(k))
		e.Add(e, term)
	}
	return e.Quo(e, pow10(10)).String()
}
