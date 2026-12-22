// pidigits, eco-single (SPEC.md, annex A.10): Gibbons' spigot on big.Int, the multiprecision
// integers of Go's standard library (math/big), which has no multiplication by a machine word: each
// multiplication by a small integer takes a big.Int built from it. For each term k:
// acc = (acc + 2 * num) * (2k + 1), den = den * (2k + 1), num = num * k; when num <= acc,
// d3 = (3 * num + acc) / den and d4 = (4 * num + acc) / den, truncated; when they agree, d3 is the
// next digit, printed (10 a line, then a tab and the count) and taken out:
// acc = (acc - d3 * den) * 10, num = num * 10.
package main

import (
	"bufio"
	"fmt"
	"math/big"
	"os"
	"strconv"
)

func main() {
	n := 27 // first argument, 27 if absent
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			panic(err)
		}
	}
	out := bufio.NewWriter(os.Stdout)
	num, acc, den := big.NewInt(1), big.NewInt(0), big.NewInt(1)
	t, d3, d4 := new(big.Int), new(big.Int), new(big.Int)
	k, i := int64(0), 0
	for i < n {
		k++
		k2 := big.NewInt(2*k + 1)
		acc.Add(acc, t.Mul(num, big.NewInt(2))).Mul(acc, k2) // acc = (acc + 2 * num) * k2
		den.Mul(den, k2)
		num.Mul(num, big.NewInt(k))
		if num.Cmp(acc) > 0 {
			continue
		}
		d3.Mul(num, big.NewInt(3)).Add(d3, acc).Quo(d3, den) // d3 = (3 * num + acc) / den
		d4.Mul(num, big.NewInt(4)).Add(d4, acc).Quo(d4, den) // d4 = (4 * num + acc) / den
		if d3.Cmp(d4) != 0 {
			continue
		}
		out.WriteByte('0' + byte(d3.Int64()))
		i++
		if i%10 == 0 {
			fmt.Fprintf(out, "\t:%d\n", i)
		}
		acc.Sub(acc, t.Mul(den, d3)).Mul(acc, big.NewInt(10)) // acc = (acc - d3 * den) * 10
		num.Mul(num, big.NewInt(10))
	}
	if i%10 != 0 { // pad the last line to 10 characters
		fmt.Fprintf(out, "%*s\t:%d\n", 10-i%10, "", i)
	}
	if err := out.Flush(); err != nil {
		panic(err)
	}
}
