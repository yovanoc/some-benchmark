// mandelbrot, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// each pixel iterated on its own in scalar 64-bit floating point, at most 50 iterations with an
// escape test after each one, 8 pixels packed per byte, each row written through a bufio.Writer
// (default size). Each product followed by an addition is converted with float64(...), which the
// Go specification defines as rounding: the compiler may not fuse it into an FMA, which would
// change the image (IEEE-strict arithmetic, as the other programs).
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
		n, _ = strconv.Atoi(os.Args[1])
	}
	rowBytes := (n + 7) / 8
	inv := 2.0 / float64(n)
	row := make([]byte, rowBytes)
	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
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
				tr = zr * zr
				ti = zi * zi
			}
			if tr+ti <= 4.0 {
				row[x/8] |= byte(0x80 >> (x % 8))
			}
		}
		out.Write(row)
	}
}
