// fannkuch-redux, single table (SPEC.md, annex A.3), one goroutine: the n! permutations of 0..n-1
// in the counting order of the annex (perm1 rotated by the counters count), one by one; each is
// copied into perm and its prefix perm[0..k], k = perm[0], reversed element by element until
// perm[0] is 0. The three arrays are [16]int32 values. Prints the checksum (flips added for even
// permutation indices, subtracted for odd ones) and the maximum number of flips.
package main

import (
	"fmt"
	"os"
	"strconv"
)

func main() {
	n := 11
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			panic(err)
		}
	}
	var perm, perm1, count [16]int32
	var maxFlips, checksum, permCount int32
	r := n
	for i := range n {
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
			for i := range (k + 1) / 2 {
				perm[i], perm[k-i] = perm[k-i], perm[i]
			}
			flips++
		}
		maxFlips = max(maxFlips, flips)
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
			for i := range r {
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
