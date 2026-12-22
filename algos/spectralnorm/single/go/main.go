// spectral-norm, single table (SPEC.md, annex A.13), one thread: 10 rounds of v = AᵗA·u, u = AᵗA·v,
// with A(i, j) = 1 / ((i+j)(i+j+1)/2 + i + 1), the denominator computed in integers then divided
// for each element (no cached matrix, no approximate reciprocal), and one scalar sum per row in the
// order j = 0 … n-1; then sqrt(u·v / v·v), each dot product a single sum in index order, printed
// with 9 decimals. Every product added to a sum is converted with float64(), which forbids Go to
// fuse them into a multiply-add (SPEC.md §4.7).
package main

import (
	"fmt"
	"math"
	"os"
	"strconv"
)

func a(i, j int) float64 {
	return 1.0 / float64((i+j)*(i+j+1)/2+i+1)
}

func av(v, out []float64) {
	for i := range out {
		s := 0.0
		for j, x := range v {
			s += float64(a(i, j) * x)
		}
		out[i] = s
	}
}

func atv(v, out []float64) {
	for i := range out {
		s := 0.0
		for j, x := range v {
			s += float64(a(j, i) * x)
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
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			panic(err)
		}
	}
	u := make([]float64, n)
	v := make([]float64, n)
	tmp := make([]float64, n)
	for i := range u {
		u[i] = 1.0
	}
	for range 10 {
		atav(u, v, tmp)
		atav(v, u, tmp)
	}
	vbv, vv := 0.0, 0.0
	for i := range u {
		vbv += float64(u[i] * v[i])
		vv += float64(v[i] * v[i])
	}
	fmt.Printf("%.9f\n", math.Sqrt(vbv/vv))
}
