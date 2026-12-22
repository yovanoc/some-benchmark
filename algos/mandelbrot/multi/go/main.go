// mandelbrot, langage pur, multi (SPEC.md, annex A.8): the single algorithm (each pixel iterated on
// its own in scalar 64-bit floating point, at most 50 iterations, escape test after each one, 8
// pixels per byte) with the rows split into T = BENCH_CPU (default: the logical processors) static
// contiguous blocks: goroutine t (a sync.WaitGroup waits for them all) computes rows n*t/T to
// n*(t+1)/T - 1 straight into the image kept in memory, which the main goroutine then writes at
// once after the header. Every product that feeds a sum is converted with float64(), which forbids
// Go to fuse them into a multiply-add (SPEC.md §4.7).
package main

import (
	"fmt"
	"os"
	"runtime"
	"strconv"
	"sync"
)

const iterations = 50

// threads is BENCH_CPU when it holds a positive integer, else the logical processors.
func threads() int {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return t
	}
	return runtime.NumCPU()
}

// rows computes rows first to last-1 of the image.
func rows(n, first, last int, image []byte) {
	rowBytes := (n + 7) / 8
	inv := 2.0 / float64(n)
	for y := first; y < last; y++ {
		row := image[y*rowBytes : (y+1)*rowBytes]
		ci := float64(float64(y)*inv) - 1.0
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
	}
}

func main() {
	n := 200
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			panic(err)
		}
	}
	nt := threads()
	image := make([]byte, n*((n+7)/8))
	var wg sync.WaitGroup
	for t := range nt {
		wg.Go(func() { rows(n, n*t/nt, n*(t+1)/nt, image) })
	}
	wg.Wait()
	fmt.Printf("P4\n%d %d\n", n, n)
	if _, err := os.Stdout.Write(image); err != nil {
		panic(err)
	}
}
