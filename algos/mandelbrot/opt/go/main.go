// mandelbrot, langage pur, opt (SPEC.md, annex A.8 and §5.4): the single algorithm (each pixel
// iterated on its own in scalar 64-bit floating point, at most 50 iterations, escape test after
// each one, 8 pixels per byte) on goroutines with a dynamic split (§5.4, family 1): the image, kept
// in memory, is cut into 64 * T blocks of contiguous rows, and T = BENCH_CPU goroutines (default:
// the logical processors; a sync.WaitGroup waits for them all) take them one at a time from an
// atomic counter, so the heavy rows across the middle of the set are shared out instead of falling
// to the middle blocks of the multi's static split. The main goroutine then writes the image row by
// row through a bufio.Writer (default size), as the single does. No other family applies: no data
// structure but the image, nothing to inline (Go can only forbid it), no allocation in the loop.
// Every product that feeds a sum is converted with float64(), which forbids Go to fuse them into a
// multiply-add (SPEC.md §4.7).
package main

import (
	"bufio"
	"fmt"
	"os"
	"runtime"
	"strconv"
	"sync"
	"sync/atomic"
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
	rowBytes := (n + 7) / 8
	image := make([]byte, n*rowBytes)
	blocks := 64 * nt
	var next atomic.Int64
	var wg sync.WaitGroup
	for range nt {
		wg.Go(func() {
			for b := int(next.Add(1) - 1); b < blocks; b = int(next.Add(1) - 1) {
				rows(n, n*b/blocks, n*(b+1)/blocks, image)
			}
		})
	}
	wg.Wait()
	out := bufio.NewWriter(os.Stdout)
	fmt.Fprintf(out, "P4\n%d %d\n", n, n)
	for y := range n {
		out.Write(image[y*rowBytes : (y+1)*rowBytes])
	}
	if err := out.Flush(); err != nil {
		panic(err)
	}
}
