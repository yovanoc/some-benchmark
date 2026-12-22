// binarytrees, opt table (SPEC.md §5.4): a copy of the multi program, as §5.4 allows when no family
// gains 3 %; the trials and their measurements are in JOURNAL.md. T goroutines taking blocks of
// trees from an atomic counter, deepest first (family 1), took 0.98 × the multi's time on the bench
// machine; sync.Pool for the nodes (family 7) made it 64 % slower; Go's standard library has no
// arena, and GOGC is runtime tuning, which §5.4 forbids. The multi's description follows.
//
// binarytrees, multi table (SPEC.md, annex A.2): the single's algorithm and trees (one allocation
// of the Go runtime per node, &Node{}, the node before its children, each tree dropped as soon as
// it is checked). The stretch tree and the long-lived tree are made on the main goroutine; the
// 2^(maxD - d + minD) trees of each depth are split into T contiguous static blocks, goroutine t
// making it*(t+1)/T - it*t/T of them, on T goroutines created then waited for (sync.WaitGroup) at
// every depth. T = BENCH_CPU, else the number of logical processors.
package main

import (
	"fmt"
	"os"
	"runtime"
	"strconv"
	"sync"
)

type Node struct {
	left, right *Node
}

func makeTree(d int) *Node {
	n := &Node{}
	if d > 0 {
		n.left = makeTree(d - 1)
		n.right = makeTree(d - 1)
	}
	return n
}

func check(n *Node) int64 {
	if n.left == nil {
		return 1
	}
	return 1 + check(n.left) + check(n.right)
}

func threads() int64 {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return int64(t)
	}
	return int64(runtime.NumCPU())
}

func main() {
	n := 21
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			panic(err)
		}
	}
	nt := threads()
	minDepth := 4
	maxDepth := max(minDepth+2, n)
	stretch := maxDepth + 1

	fmt.Printf("stretch tree of depth %d\t check: %d\n", stretch, check(makeTree(stretch)))

	longLived := makeTree(maxDepth)
	for d := minDepth; d <= maxDepth; d += 2 {
		it := int64(1) << (maxDepth - d + minDepth)
		checks := make([]int64, nt)
		var wg sync.WaitGroup
		for t := range nt {
			wg.Go(func() {
				var c int64
				for range it*(t+1)/nt - it*t/nt {
					c += check(makeTree(d))
				}
				checks[t] = c
			})
		}
		wg.Wait()
		var c int64
		for _, ct := range checks {
			c += ct
		}
		fmt.Printf("%d\t trees of depth %d\t check: %d\n", it, d, c)
	}
	fmt.Printf("long lived tree of depth %d\t check: %d\n", maxDepth, check(longLived))
}
