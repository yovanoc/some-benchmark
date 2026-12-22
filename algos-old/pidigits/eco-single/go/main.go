// pidigits, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// the spigot of Gibbons (num, acc, den), one term per step and one digit test with two
// divisions, with the multiprecision integers of the standard library (math/big).
package main

import (
	"bufio"
	"fmt"
	"math/big"
	"os"
	"strconv"
)

func main() {
	n := 27
	if len(os.Args) > 1 {
		n, _ = strconv.Atoi(os.Args[1])
	}
	out := bufio.NewWriter(os.Stdout)
	num, acc, den := big.NewInt(1), big.NewInt(0), big.NewInt(1)
	d3, d4, t := new(big.Int), new(big.Int), new(big.Int)
	line := make([]byte, 10)
	i := 0
	for k := int64(1); i < n; k++ {
		k2 := big.NewInt(2*k + 1)
		acc.Add(acc, t.Mul(num, big.NewInt(2))) // acc = (acc + 2 num) * k2
		acc.Mul(acc, k2)
		den.Mul(den, k2)              // den = den * k2
		num.Mul(num, big.NewInt(k)) // num = num * k
		if num.Cmp(acc) > 0 {
			continue
		}
		d3.Quo(t.Add(t.Mul(num, big.NewInt(3)), acc), den) // d3 = (3 num + acc) / den
		d4.Quo(t.Add(t.Mul(num, big.NewInt(4)), acc), den) // d4 = (4 num + acc) / den
		if d3.Cmp(d4) != 0 {
			continue
		}
		digit := d3.Int64()
		line[i%10] = byte('0' + digit)
		i++
		if i%10 == 0 {
			fmt.Fprintf(out, "%s\t:%d\n", line, i)
		}
		acc.Sub(acc, t.Mul(den, big.NewInt(digit))) // acc = (acc - digit den) * 10
		acc.Mul(acc, big.NewInt(10))
		num.Mul(num, big.NewInt(10)) // num = num * 10
	}
	if i%10 != 0 {
		for j := i % 10; j < 10; j++ {
			line[j] = ' '
		}
		fmt.Fprintf(out, "%s\t:%d\n", line, i)
	}
	out.Flush()
}
