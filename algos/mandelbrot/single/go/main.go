// mandelbrot, langage pur, single (SPEC.md, annex A.8): an n x n bitmap of the Mandelbrot set,
// written as a binary PBM. Each pixel c = (x * inv - 1.5, y * inv - 1.0), inv = 2 / n, is iterated
// on its own in scalar 64-bit floating point, z = z^2 + c from z = 0, at most 50 times, with the
// escape test after each iteration; a pixel still inside sets its bit in the row (leftmost pixel in
// the most significant bit). One goroutine; each row goes through a bufio.Writer (default size) as
// soon as it is computed. Every product that feeds a sum is converted with float64(), which forbids
// Go to fuse them into a multiply-add (SPEC.md §4.7).
package main

import (
	"bufio"
	"fmt"
	"os"
	"strconv"
)

const iterations = 50

func main() {
	n := 200
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			panic(err)
		}
	}
	rowBytes := (n + 7) / 8
	inv := 2.0 / float64(n)
	row := make([]byte, rowBytes)
	out := bufio.NewWriter(os.Stdout)
	fmt.Fprintf(out, "P4\n%d %d\n", n, n)
	for y := 0; y < n; y++ {
		ci := float64(float64(y)*inv) - 1.0
		clear(row)
		for x := 0; x < n; x++ {
			cr := float64(float64(x)*inv) - 1.5
			var zr, zi, tr, ti float64
			for i := 0; i < iterations && tr+ti <= 4.0; i++ {
				zi = float64(2.0*zr*zi) + ci
				zr = tr - ti + cr
				tr = float64(zr * zr)
				ti = float64(zi * zi)
			}
			if tr+ti <= 4.0 {
				row[x/8] |= 0x80 >> (x % 8)
			}
		}
		out.Write(row)
	}
	if err := out.Flush(); err != nil {
		panic(err)
	}
}
