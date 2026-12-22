// fannkuch-redux, opt table (SPEC.md §5.4, annex A.3): a copy of the multi program, as §5.4
// allows when no family gains 3 %; the trials and their measurements are in JOURNAL.md. Blocks
// of permutations taken one by one from an atomic counter (family 1) took 0.988 × the multi's
// time on the bench machine: every permutation costs about the same, so the multi's static
// split is already balanced. n is read at run time (family 2), the arrays are already local
// values of a primitive type (families 3, 5 and 6), and nothing is allocated per permutation
// (family 7). The multi's description follows.
//
// fannkuch-redux, multi table (SPEC.md, annex A.3): the single's algorithm, with the n! permutations
// numbered in its counting order and split into T = BENCH_CPU contiguous blocks of indices
// [n!*t/T, n!*(t+1)/T) (64-bit bounds), one goroutine per block, started once and awaited with a
// sync.WaitGroup. Each goroutine rebuilds the generator state at the first index of its block
// (factorial number system), then flips each permutation element by element in [16]int32 arrays
// as the single does; the sign of a permutation's flips in the checksum follows its global index.
// The checksums are added and the maximums combined on the main goroutine.
package main

import (
	"fmt"
	"os"
	"runtime"
	"strconv"
	"sync"
)

// block is bloc(first, last) of the annex: the checksum and maximum flips of the permutations of
// indices first .. last-1.
func block(n int, first, last int64) (int64, int32) {
	var checksum int64
	var maxFlips int32
	if first >= last {
		return checksum, maxFlips
	}
	var perm, perm1, count [16]int32
	for i := range n {
		perm1[i] = int32(i)
	}
	idx := first
	f := int64(1) // (n-1)!
	for i := 2; i < n; i++ {
		f *= int64(i)
	}
	for i := n - 1; i >= 1; i-- {
		d := idx / f
		idx %= f
		count[i] = int32(i + 1 - int(d))
		for range d {
			p0 := perm1[0]
			for j := range i {
				perm1[j] = perm1[j+1]
			}
			perm1[i] = p0
		}
		f /= int64(i)
	}
	r := 1
	for p := first; ; p++ {
		copy(perm[:n], perm1[:n])
		var flips int32
		for k := perm[0]; k != 0; k = perm[0] {
			for i := range (k + 1) / 2 {
				perm[i], perm[k-i] = perm[k-i], perm[i]
			}
			flips++
		}
		maxFlips = max(maxFlips, flips)
		if p%2 == 0 {
			checksum += int64(flips)
		} else {
			checksum -= int64(flips)
		}
		if p+1 == last {
			return checksum, maxFlips
		}
		for {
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
		for r != 1 {
			count[r-1] = int32(r)
			r--
		}
	}
}

// threads is T: BENCH_CPU when it holds a positive integer, else the number of logical processors.
func threads() int64 {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return int64(t)
	}
	return int64(runtime.NumCPU())
}

func main() {
	n := 11
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			panic(err)
		}
	}
	nt := threads()
	total := int64(1) // n!
	for i := 2; i <= n; i++ {
		total *= int64(i)
	}
	checksums := make([]int64, nt)
	maxFlips := make([]int32, nt)
	var wg sync.WaitGroup
	for t := range nt {
		wg.Go(func() {
			checksums[t], maxFlips[t] = block(n, total*t/nt, total*(t+1)/nt)
		})
	}
	wg.Wait()
	var checksum int64
	var flips int32
	for t := range nt {
		checksum += checksums[t]
		flips = max(flips, maxFlips[t])
	}
	fmt.Printf("%d\nPfannkuchen(%d) = %d\n", checksum, n, flips)
}
