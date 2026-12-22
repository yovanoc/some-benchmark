// mandelbrot, optimized table (see SPEC.md, section 5.4), the multi-thread algorithm: the single-thread
// algorithm on blocks of contiguous rows (64 per thread) taken dynamically by BENCH_CPU goroutines
// from an atomic counter (sync.WaitGroup), the image kept in memory and written once all the
// goroutines are done. Each product followed by an addition is converted with float64(...), which
// forbids its fusion into an FMA (IEEE-strict arithmetic, as the other programs).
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
	blocks := int64(64 * nt)
	var next atomic.Int64
	var wg sync.WaitGroup
	for t := 0; t < nt; t++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for {
				b := next.Add(1) - 1
				if b >= blocks {
					return
				}
				rows(n, int(int64(n)*b/blocks), int(int64(n)*(b+1)/blocks), image)
			}
		}()
	}
	wg.Wait()
	out := bufio.NewWriter(os.Stdout)
	fmt.Fprintf(out, "P4\n%d %d\n", n, n)
	out.Write(image)
	out.Flush()
}
