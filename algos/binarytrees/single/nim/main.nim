# binarytrees, single table (SPEC.md, annex A.2), on one thread. Perfect binary trees whose nodes
# hold their two children and nothing else, one `ref object` per node from the default memory
# management (ORC), the node allocated before its children, left then right. check counts the
# nodes recursively; each tree is freed node by node by ORC when its last reference ends, as soon
# as it is checked. A stretch tree of depth maxD + 1, then a long-lived tree of depth maxD kept to
# the end, then 2^(maxD - d + minD) trees of each depth d = minD, minD + 2, ..., maxD.
# Not verified: written without a Nim toolchain.

import std/[os, strutils]

type Node = ref object
  left, right: Node

proc make(d: int): Node =
  result = Node()
  if d > 0:
    result.left = make(d - 1)
    result.right = make(d - 1)

proc check(n: Node): int =
  if n.left == nil: 1 else: 1 + check(n.left) + check(n.right)

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 21
  let minDepth = 4
  let maxDepth = max(minDepth + 2, n)
  let stretch = maxDepth + 1

  # The temporary tree is freed at the end of the statement.
  echo "stretch tree of depth ", stretch, "\t check: ", check(make(stretch))

  let longLived = make(maxDepth)
  var d = minDepth
  while d <= maxDepth:
    let it = 1 shl (maxDepth - d + minDepth)
    var c = 0
    for _ in 0 ..< it:
      c += check(make(d))
    echo it, "\t trees of depth ", d, "\t check: ", c
    d += 2
  echo "long lived tree of depth ", maxDepth, "\t check: ", check(longLived)

main()
