// fannkuch-redux, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// permutations in counting order of single/c/main.c, each one copied and flipped
// element by element; no vector, no shuffle table, no packed integer.
package main

import (
	"fmt"
	"os"
	"strconv"
)

func main() {
	n := 11
	if len(os.Args) > 1 {
		n, _ = strconv.Atoi(os.Args[1])
	}
	var perm, perm1, count [16]int32
	var maxFlips, checksum, permCount int32
	r := n
	for i := 0; i < n; i++ {
		perm1[i] = int32(i)
	}
	for {
		for r != 1 {
			count[r-1] = int32(r)
			r--
		}
		copy(perm[:n], perm1[:n])
		var flips int32
		for k := perm[0]; k != 0; k = perm[0] {
			k2 := (k + 1) >> 1
			for i := int32(0); i < k2; i++ {
				perm[i], perm[k-i] = perm[k-i], perm[i]
			}
			flips++
		}
		if flips > maxFlips {
			maxFlips = flips
		}
		if permCount%2 == 0 {
			checksum += flips
		} else {
			checksum -= flips
		}
		for {
			if r == n {
				fmt.Printf("%d\nPfannkuchen(%d) = %d\n", checksum, n, maxFlips)
				return
			}
			p0 := perm1[0]
			for i := 0; i < r; i++ {
				perm1[i] = perm1[i+1]
			}
			perm1[r] = p0
			count[r]--
			if count[r] > 0 {
				break
			}
			r++
		}
		permCount++
	}
}
