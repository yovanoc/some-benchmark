# binarytrees, multi table (SPEC.md, annex A.2): the single's algorithm and trees (one `ref object`
# per node from the default memory management, ORC, the node before its children, each tree freed
# node by node by ORC as soon as it is checked). The stretch tree and the long-lived tree are made
# on the main thread; the 2^(maxD - d + minD) trees of each depth are split into T contiguous static
# blocks, thread t making it*(t+1)/T - it*t/T of them, on T threads of std/typedthreads created then
# joined at every depth. Each tree is made, checked and freed by one thread. T = BENCH_CPU, else the
# number of logical processors.
# Not verified: written without a Nim toolchain.

import std/[cpuinfo, os, strutils, typedthreads]

type
  Node = ref object
    left, right: Node
  Job = object
    depth, count: int
    sum: ptr int

proc make(d: int): Node =
  result = Node()
  if d > 0:
    result.left = make(d - 1)
    result.right = make(d - 1)

proc check(n: Node): int =
  if n.left == nil: 1 else: 1 + check(n.left) + check(n.right)

proc trees(job: Job) {.thread.} =
  var c = 0
  for _ in 0 ..< job.count:
    c += check(make(job.depth))
  job.sum[] = c

proc threadCount(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = max(1, countProcessors())

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 21
  let nt = threadCount()
  let minDepth = 4
  let maxDepth = max(minDepth + 2, n)
  let stretch = maxDepth + 1
  var sums = newSeq[int](nt)
  var running = newSeq[Thread[Job]](nt)

  echo "stretch tree of depth ", stretch, "\t check: ", check(make(stretch))

  let longLived = make(maxDepth)
  var d = minDepth
  while d <= maxDepth:
    let it = 1 shl (maxDepth - d + minDepth)
    for t in 0 ..< nt:
      createThread(running[t], trees,
        Job(depth: d, count: it * (t + 1) div nt - it * t div nt, sum: addr sums[t]))
    joinThreads(running)
    var c = 0
    for s in sums: c += s
    echo it, "\t trees of depth ", d, "\t check: ", c
    d += 2
  echo "long lived tree of depth ", maxDepth, "\t check: ", check(longLived)

main()
