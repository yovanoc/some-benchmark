// fannkuch-redux, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table,
// the n! permutations, in the counting order of the single-thread program, cut into 16 blocks of
// indices per goroutine, taken by BENCH_CPU goroutines from an atomic counter (dynamic chunks);
// each block rebuilds the generator state at its start (factorial number system).
package main

import (
	"fmt"
	"os"
	"runtime"
	"strconv"
	"sync"
	"sync/atomic"
)

func block(n int, first, last int64) (int64, int32) {
	var checksum int64
	var maxFlips int32
	if first >= last {
		return 0, 0
	}
	var perm, perm1, count [16]int32
	for i := 0; i < n; i++ {
		perm1[i] = int32(i)
	}
	idx := first
	f := int64(1)
	for i := 1; i < n; i++ {
		f *= int64(i)
	}
	for i := n - 1; i > 0; i-- {
		d := idx / f
		idx %= f
		count[i] = int32(i+1) - int32(d)
		for s := int64(0); s < d; s++ {
			p0 := perm1[0]
			for j := 0; j < i; j++ {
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
			k2 := (k + 1) >> 1
			for i := int32(0); i < k2; i++ {
				perm[i], perm[k-i] = perm[k-i], perm[i]
			}
			flips++
		}
		if flips > maxFlips {
			maxFlips = flips
		}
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
		for r != 1 {
			count[r-1] = int32(r)
			r--
		}
	}
}

func threads() int64 {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return int64(t)
	}
	return int64(runtime.NumCPU())
}

func main() {
	n := 11
	if len(os.Args) > 1 {
		n, _ = strconv.Atoi(os.Args[1])
	}
	nt := threads()
	total := int64(1)
	for i := 2; i <= n; i++ {
		total *= int64(i)
	}
	blocks := nt * 16
	var next atomic.Int64
	checksums := make([]int64, nt)
	flips := make([]int32, nt)
	var wg sync.WaitGroup
	for t := int64(0); t < nt; t++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for {
				b := next.Add(1) - 1
				if b >= blocks {
					return
				}
				c, f := block(n, total*b/blocks, total*(b+1)/blocks)
				checksums[t] += c
				flips[t] = max(flips[t], f)
			}
		}()
	}
	wg.Wait()
	var checksum int64
	var maxFlips int32
	for t := range checksums {
		checksum += checksums[t]
		maxFlips = max(maxFlips, flips[t])
	}
	fmt.Printf("%d\nPfannkuchen(%d) = %d\n", checksum, n, maxFlips)
}
