// mandelbrot, multithreaded, the plain algorithm of the multi-thread table (see multi/README.md):
// the single-thread algorithm on BENCH_CPU blocks of contiguous rows, one goroutine per block
// (sync.WaitGroup), the image kept in memory and written once all the goroutines are done. Each
// product followed by an addition is converted with float64(...), which forbids its fusion into
// an FMA (IEEE-strict arithmetic, as the other programs).
package main

import (
	"bufio"
	"fmt"
	"os"
	"runtime"
	"strconv"
	"sync"
)

const iterations = 50

func threads() int {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return t
	}
	return runtime.NumCPU()
}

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
				tr = zr * zr
				ti = zi * zi
			}
			if tr+ti <= 4.0 {
				row[x/8] |= byte(0x80 >> (x % 8))
			}
		}
	}
}

func main() {
	n := 200
	if len(os.Args) > 1 {
		n, _ = strconv.Atoi(os.Args[1])
	}
	nt := threads()
	image := make([]byte, (n+7)/8*n)
	var wg sync.WaitGroup
	for t := 0; t < nt; t++ {
		first, last := n*t/nt, n*(t+1)/nt
		wg.Add(1)
		go func() {
			defer wg.Done()
			rows(n, first, last, image)
		}()
	}
	wg.Wait()
	out := bufio.NewWriter(os.Stdout)
	fmt.Fprintf(out, "P4\n%d %d\n", n, n)
	out.Write(image)
	out.Flush()
}
