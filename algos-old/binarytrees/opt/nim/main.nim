# binary-trees, optimized table (see SPEC.md, section 5.4): the single-thread algorithm, with the trees of
# every depth spread over BENCH_CPU threads (std/typedthreads) that take chunks from an atomic
# counter (dynamic chunks). Nim has no arena in its standard library: each node stays a
# `ref object` of the default memory management (ORC), marked {.acyclic.}: a tree has no cycle,
# so ORC does not look for cycles through the nodes (memory annotation of the optimized table).

import std/[atomics, cpuinfo, os, strutils, typedthreads]

type
  Node {.acyclic.} = ref object   # a tree has no cycle: ORC skips cycle collection for nodes
    left, right: Node
  Chunk = object
    k, count: int
  Job = object
    chunks: ptr seq[Chunk]
    next: ptr Atomic[int]
    minDepth: int
    local: ptr seq[int]

proc bottomUp(depth: int): Node =
  result = Node()
  if depth > 0:
    result.left = bottomUp(depth - 1)
    result.right = bottomUp(depth - 1)

proc check(n: Node): int =
  if n.left == nil: 1 else: 1 + check(n.left) + check(n.right)

proc worker(job: Job) {.thread.} =
  while true:
    let i = job.next[].fetchAdd(1, moRelaxed)
    if i >= job.chunks[].len: break
    let ch = job.chunks[][i]
    let d = job.minDepth + 2 * ch.k
    var c = 0
    for _ in 0 ..< ch.count:
      c += check(bottomUp(d))
    job.local[][ch.k] += c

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
  let nd = (maxDepth - minDepth) div 2 + 1
  var chunks: seq[Chunk]
  for k in 0 ..< nd:
    let it = 1 shl (maxDepth - (minDepth + 2 * k) + minDepth)
    let cs = max(1, it div (8 * nt))
    var done = 0
    while done < it:
      chunks.add Chunk(k: k, count: min(cs, it - done))
      done += cs
  var next: Atomic[int]
  next.store(0)
  var locals = newSeq[seq[int]](nt)
  for w in 0 ..< nt: locals[w] = newSeq[int](nd)
  var running = newSeq[Thread[Job]](nt)
  for w in 0 ..< nt:
    createThread(running[w], worker, Job(chunks: addr chunks, next: addr next, minDepth: minDepth,
      local: addr locals[w]))
  joinThreads(running)
  for k in 0 ..< nd:
    let d = minDepth + 2 * k
    var c = 0
    for w in 0 ..< nt: c += locals[w][k]
    output.add $(1 shl (maxDepth - d + minDepth)) & "\t trees of depth " & $d & "\t check: " & $c & "\n"
  output.add "long lived tree of depth " & $maxDepth & "\t check: " & $check(longLived) & "\n"
  stdout.write(output)

main()
