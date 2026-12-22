// binarytrees, single table (SPEC.md, annex A.2), on one goroutine. Perfect binary trees whose
// nodes hold their two children and nothing else, one allocation of the Go runtime per node
// (&Node{}, its garbage collector with default settings), the node allocated before its children,
// left then right. check counts the nodes recursively; each tree is dropped (its last reference
// ends) as soon as it is checked. A stretch tree of depth maxD + 1, then a long-lived tree of depth
// maxD kept to the end, then 2^(maxD - d + minD) trees of each depth d = minD, minD + 2, ..., maxD.
package main

import (
	"fmt"
	"os"
	"strconv"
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

func main() {
	n := 21
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			panic(err)
		}
	}
	minDepth := 4
	maxDepth := max(minDepth+2, n)
	stretch := maxDepth + 1

	fmt.Printf("stretch tree of depth %d\t check: %d\n", stretch, check(makeTree(stretch)))

	longLived := makeTree(maxDepth)
	for d := minDepth; d <= maxDepth; d += 2 {
		it := int64(1) << (maxDepth - d + minDepth)
		var c int64
		for range it {
			c += check(makeTree(d))
		}
		fmt.Printf("%d\t trees of depth %d\t check: %d\n", it, d, c)
	}
	fmt.Printf("long lived tree of depth %d\t check: %d\n", maxDepth, check(longLived))
}
