// spectral-norm, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table, each
// matrix-vector product split into BENCH_CPU blocks of contiguous rows, one goroutine per block
// (the Go runtime runs them on its pool of threads), started then waited (sync.WaitGroup) for every
// product. Each product added to a sum is converted with float64(...), which forbids its fusion
// into an FMA (IEEE-strict arithmetic, as the other programs). The program is the one of the multi-
// thread table.
package main

import (
	"bufio"
	"fmt"
	"math"
	"os"
	"runtime"
	"strconv"
	"sync"
)

func a(i, j int) float64 {
	return 1.0 / float64((i+j)*(i+j+1)/2+i+1)
}

func threads() int {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return t
	}
	return runtime.NumCPU()
}

func product(nt int, v, out []float64, transposed bool) {
	n := len(v)
	var wg sync.WaitGroup
	for t := 0; t < nt; t++ {
		from, to := n*t/nt, n*(t+1)/nt
		wg.Add(1)
		go func() {
			defer wg.Done()
			for i := from; i < to; i++ {
				s := 0.0
				for j := 0; j < n; j++ {
					if transposed {
						s += float64(a(j, i) * v[j])
					} else {
						s += float64(a(i, j) * v[j])
					}
				}
				out[i] = s
			}
		}()
	}
	wg.Wait()
}

func main() {
	n := 5500
	if len(os.Args) > 1 {
		n, _ = strconv.Atoi(os.Args[1])
	}
	nt := threads()
	u := make([]float64, n)
	v := make([]float64, n)
	t := make([]float64, n)
	for i := range u {
		u[i] = 1
	}
	for i := 0; i < 10; i++ {
		product(nt, u, t, false)
		product(nt, t, v, true)
		product(nt, v, t, false)
		product(nt, t, u, true)
	}
	vbv, vv := 0.0, 0.0
	for i := 0; i < n; i++ {
		vbv += float64(u[i] * v[i])
		vv += float64(v[i] * v[i])
	}
	out := bufio.NewWriter(os.Stdout)
	fmt.Fprintf(out, "%.9f\n", math.Sqrt(vbv/vv))
	out.Flush()
}
