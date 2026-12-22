# binary-trees, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
# each node a `ref object` of the default Nim memory management (ORC), each tree released as
# soon as it is checked; no pool and no arena.

import std/[os, strutils]

type Node = ref object
  left, right: Node

# The node is allocated before its children (left, then right), in the order of the C program.
proc bottomUp(depth: int): Node =
  result = Node()
  if depth > 0:
    result.left = bottomUp(depth - 1)
    result.right = bottomUp(depth - 1)

proc check(n: Node): int =
  if n.left == nil: 1 else: 1 + check(n.left) + check(n.right)

let n = if paramCount() > 0: parseInt(paramStr(1)) else: 21
let minDepth = 4
let maxDepth = max(minDepth + 2, n)
let stretch = maxDepth + 1
var output = ""
output.add "stretch tree of depth " & $stretch & "\t check: " & $check(bottomUp(stretch)) & "\n"
let longLived = bottomUp(maxDepth)
var d = minDepth
while d <= maxDepth:
  let iterations = 1 shl (maxDepth - d + minDepth)
  var c = 0
  for _ in 0 ..< iterations:
    c += check(bottomUp(d))
  output.add $iterations & "\t trees of depth " & $d & "\t check: " & $c & "\n"
  d += 2
output.add "long lived tree of depth " & $maxDepth & "\t check: " & $check(longLived) & "\n"
stdout.write(output)
