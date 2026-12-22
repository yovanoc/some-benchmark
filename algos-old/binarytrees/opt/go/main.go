// binary-trees, optimized table (see SPEC.md, section 5.4): the single-thread algorithm, with the trees
// of every depth spread over BENCH_CPU goroutines that take chunks from an atomic counter
// (dynamic chunks). Go has no arena in its default build (GOEXPERIMENT=arenas is not standard):
// each node stays a heap allocation of the Go runtime (garbage collector, default settings).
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

func threads() int {
	if t, err := strconv.Atoi(os.Getenv("BENCH_CPU")); err == nil && t > 0 {
		return t
	}
	return runtime.NumCPU()
}

type chunk struct {
	k     int
	count int64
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
	nd := (maxDepth-minDepth)/2 + 1
	var chunks []chunk
	for k := 0; k < nd; k++ {
		d := minDepth + 2*k
		it := int64(1) << (maxDepth - d + minDepth)
		cs := max(1, it/int64(8*nt))
		for done := int64(0); done < it; done += cs {
			chunks = append(chunks, chunk{k, min(cs, it-done)})
		}
	}
	var next atomic.Int64
	locals := make([][]int64, nt)
	var wg sync.WaitGroup
	for w := 0; w < nt; w++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			local := make([]int64, nd)
			for {
				i := next.Add(1) - 1
				if i >= int64(len(chunks)) {
					break
				}
				ch := chunks[i]
				d := minDepth + 2*ch.k
				var c int64
				for j := int64(0); j < ch.count; j++ {
					c += check(bottomUp(d))
				}
				local[ch.k] += c
			}
			locals[w] = local
		}()
	}
	wg.Wait()
	for k := 0; k < nd; k++ {
		d := minDepth + 2*k
		var c int64
		for _, l := range locals {
			c += l[k]
		}
		fmt.Fprintf(out, "%d\t trees of depth %d\t check: %d\n", int64(1)<<(maxDepth-d+minDepth), d, c)
	}
	fmt.Fprintf(out, "long lived tree of depth %d\t check: %d\n", maxDepth, check(longLived))
}
