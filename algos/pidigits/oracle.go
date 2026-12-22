// Oracle of pidigits: prints, byte for byte, what every pidigits program must print (SPEC.md §8).
// It follows the « Algorithme » block of annexe A.10 (Gibbons' spigot, the same operations in
// single and eco-single), with math/big doing the arithmetic; it shares no code with the
// programs it checks.
//
// Run from the repository root:
//
//	go run algos/pidigits/oracle.go $(cat algos/pidigits/args.txt) | cmp - algos/pidigits/expected.txt
//	go run algos/pidigits/oracle.go 10000 | shasum -a 256   # against algos/pidigits/expected-sha256.txt
package main

import (
	"bufio"
	"fmt"
	"math/big"
	"os"
	"strconv"
	"strings"
)

func main() {
	n := 27 // first argument, 27 if absent
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil || n < 0 {
			fmt.Fprintln(os.Stderr, "usage: go run algos/pidigits/oracle.go [n >= 0]")
			os.Exit(2)
		}
	}
	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()

	// Signed integers: acc goes negative; Quo truncates, and its operands here are positive.
	num, acc, den := big.NewInt(1), big.NewInt(0), big.NewInt(1)
	t, d3, d4 := new(big.Int), new(big.Int), new(big.Int)
	k, i := int64(0), 0
	for i < n {
		k++
		k2 := big.NewInt(2*k + 1)
		acc.Add(acc, t.Mul(num, big.NewInt(2))).Mul(acc, k2) // acc = (acc + 2 * num) * k2
		den.Mul(den, k2)
		num.Mul(num, big.NewInt(k))
		if num.Cmp(acc) > 0 { // true too when acc < 0
			continue
		}
		d3.Mul(num, big.NewInt(3)).Add(d3, acc).Quo(d3, den) // d3 = (3 * num + acc) / den
		d4.Mul(num, big.NewInt(4)).Add(d4, acc).Quo(d4, den) // d4 = (4 * num + acc) / den
		if d3.Cmp(d4) != 0 {
			continue
		}
		out.WriteString(d3.String())
		i++
		if i%10 == 0 {
			fmt.Fprintf(out, "\t:%d\n", i)
		}
		acc.Sub(acc, t.Mul(den, d3)).Mul(acc, big.NewInt(10)) // acc = (acc - d3 * den) * 10
		num.Mul(num, big.NewInt(10))
	}
	if i%10 != 0 { // pad the last line to 10 digits
		fmt.Fprintf(out, "%s\t:%d\n", strings.Repeat(" ", 10-i%10), i)
	}
}
