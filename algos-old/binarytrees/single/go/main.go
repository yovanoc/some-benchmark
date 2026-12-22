// binary-trees, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// each node a heap allocation of the default Go runtime (its garbage collector, default
// settings), each tree dropped as soon as it is checked; no pool and no arena.
package main

import (
	"bufio"
	"fmt"
	"os"
	"strconv"
)

type Node struct {
	left, right *Node
}

// The node is allocated before its children (left, then right), in the order of the C program.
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

func main() {
	n := 21
	if len(os.Args) > 1 {
		n, _ = strconv.Atoi(os.Args[1])
	}
	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
	minDepth := 4
	maxDepth := max(minDepth+2, n)
	stretch := maxDepth + 1
	fmt.Fprintf(out, "stretch tree of depth %d\t check: %d\n", stretch, check(bottomUp(stretch)))
	longLived := bottomUp(maxDepth)
	for d := minDepth; d <= maxDepth; d += 2 {
		iterations := int64(1) << (maxDepth - d + minDepth)
		var c int64
		for i := int64(0); i < iterations; i++ {
			c += check(bottomUp(d))
		}
		fmt.Fprintf(out, "%d\t trees of depth %d\t check: %d\n", iterations, d, c)
	}
	fmt.Fprintf(out, "long lived tree of depth %d\t check: %d\n", maxDepth, check(longLived))
}
