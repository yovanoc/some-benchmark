# binary-trees, multithreaded, the plain algorithm of the multi-thread table (see multi/README.md):
# the single-thread algorithm, the trees of each depth shared between BENCH_CPU threads
# (std/typedthreads, contiguous blocks) for every depth; each node a `ref object` of the default
# Nim memory management (ORC), allocated and released by the thread that checks its tree.

import std/[cpuinfo, os, strutils, typedthreads]

type
  Node = ref object
    left, right: Node
  Job = object
    depth, count: int
    check: ptr int

proc bottomUp(depth: int): Node =
  result = Node()
  if depth > 0:
    result.left = bottomUp(depth - 1)
    result.right = bottomUp(depth - 1)

proc check(n: Node): int =
  if n.left == nil: 1 else: 1 + check(n.left) + check(n.right)

proc trees(job: Job) {.thread.} =
  var c = 0
  for _ in 0 ..< job.count:
    c += check(bottomUp(job.depth))
  job.check[] = c

proc threads(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = countProcessors()

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 21
  let nt = threads()
  let minDepth = 4
  let maxDepth = max(minDepth + 2, n)
  let stretch = maxDepth + 1
  var output = ""
  output.add "stretch tree of depth " & $stretch & "\t check: " & $check(bottomUp(stretch)) & "\n"
  let longLived = bottomUp(maxDepth)
  var checks = newSeq[int](nt)
  var running = newSeq[Thread[Job]](nt)
  var d = minDepth
  while d <= maxDepth:
    let iterations = 1 shl (maxDepth - d + minDepth)
    for t in 0 ..< nt:
      createThread(running[t], trees, Job(depth: d, count: iterations * (t + 1) div nt - iterations * t div nt,
        check: addr checks[t]))
    joinThreads(running)
    var c = 0
    for x in checks: c += x
    output.add $iterations & "\t trees of depth " & $d & "\t check: " & $c & "\n"
    d += 2
  output.add "long lived tree of depth " & $maxDepth & "\t check: " & $check(longLived) & "\n"
  stdout.write(output)

main()
