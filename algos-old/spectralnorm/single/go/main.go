// spectral-norm, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// A(i, j) computed and divided for each element, one scalar sum per row. Each product added to a
// sum is converted with float64(...), which the Go specification defines as rounding: the
// compiler may not fuse it into an FMA (IEEE-strict arithmetic, as the other programs).
package main

import (
	"bufio"
	"fmt"
	"math"
	"os"
	"strconv"
)

func a(i, j int) float64 {
	return 1.0 / float64((i+j)*(i+j+1)/2+i+1)
}

func av(v, out []float64) {
	n := len(v)
	for i := 0; i < n; i++ {
		s := 0.0
		for j := 0; j < n; j++ {
			s += float64(a(i, j) * v[j])
		}
		out[i] = s
	}
}

func atv(v, out []float64) {
	n := len(v)
	for i := 0; i < n; i++ {
		s := 0.0
		for j := 0; j < n; j++ {
			s += float64(a(j, i) * v[j])
		}
		out[i] = s
	}
}

func atav(v, out, tmp []float64) {
	av(v, tmp)
	atv(tmp, out)
}

func main() {
	n := 5500
	if len(os.Args) > 1 {
		n, _ = strconv.Atoi(os.Args[1])
	}
	u := make([]float64, n)
	v := make([]float64, n)
	tmp := make([]float64, n)
	for i := range u {
		u[i] = 1
	}
	for i := 0; i < 10; i++ {
		atav(u, v, tmp)
		atav(v, u, tmp)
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
