// binary-trees, multithreaded, the plain algorithm of the multi-thread table (see multi/README.md):
// the single-thread algorithm, the trees of each depth shared between BENCH_CPU goroutines
// (contiguous blocks, sync.WaitGroup) for every depth; each node a heap allocation of the Go
// runtime (garbage collector, default settings).
package main

import (
	"bufio"
	"fmt"
	"os"
	"runtime"
	"strconv"
	"sync"
)

type Node struct {
	left, right *Node
}

func bottomUp(depth int) *Node {
	n := &Node{}
	if depth > 0 {
		n.left = bottomUp(depth - 1)
		n.right = bottomUp(depth - 1)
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
		n, _ = strconv.Atoi(os.Args[1])
	}
	nt := threads()
	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
	minDepth := 4
	maxDepth := max(minDepth+2, n)
	stretch := maxDepth + 1
	fmt.Fprintf(out, "stretch tree of depth %d\t check: %d\n", stretch, check(bottomUp(stretch)))
	longLived := bottomUp(maxDepth)
	for d := minDepth; d <= maxDepth; d += 2 {
		iterations := int64(1) << (maxDepth - d + minDepth)
		checks := make([]int64, nt)
		var wg sync.WaitGroup
		for t := int64(0); t < nt; t++ {
			count := iterations*(t+1)/nt - iterations*t/nt
			wg.Add(1)
			go func() {
				defer wg.Done()
				var c int64
				for i := int64(0); i < count; i++ {
					c += check(bottomUp(d))
				}
				checks[t] = c
			}()
		}
		wg.Wait()
		var c int64
		for _, x := range checks {
			c += x
		}
		fmt.Fprintf(out, "%d\t trees of depth %d\t check: %d\n", iterations, d, c)
	}
	fmt.Fprintf(out, "long lived tree of depth %d\t check: %d\n", maxDepth, check(longLived))
}
