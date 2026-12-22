# binarytrees, opt table (SPEC.md §5.4): the single's algorithm and trees (one `ref object` per node
# from the default memory management, ORC, the node allocated before its children, left then right,
# each tree freed node by node by ORC as soon as it is checked), with two families:
# - 1, parallelism: T threads of std/typedthreads, the main thread among them, take tasks one by one
#   from an atomic counter: the stretch tree, then blocks of about it / 8T trees of each depth,
#   deepest first. The main thread first makes and checks the long-lived tree, kept to the end.
#   Each tree is made, checked and freed by one thread.
# - 7, the {.acyclic.} annotation on the node: a tree has no cycle, so ORC does not look for cycles
#   through its nodes. Nim's standard library has no arena.
# T = BENCH_CPU, else the number of logical processors.
# Not verified: written without a Nim toolchain.

import std/[atomics, cpuinfo, os, strutils, typedthreads]

type
  Node {.acyclic.} = ref object
    left, right: Node
  Task = object
    depth, count: int
    slot: int # 0: the stretch tree; 1 + k: the trees of depth minD + 2k
  Worker = object
    tasks: ptr seq[Task]
    next: ptr Atomic[int]
    sums: ptr seq[int] # this thread's checks, by slot

proc make(d: int): Node =
  result = Node()
  if d > 0:
    result.left = make(d - 1)
    result.right = make(d - 1)

proc check(n: Node): int =
  if n.left == nil: 1 else: 1 + check(n.left) + check(n.right)

proc work(w: Worker) {.thread.} =
  while true:
    let i = w.next[].fetchAdd(1, moRelaxed)
    if i >= w.tasks[].len: break
    let task = w.tasks[][i]
    var c = 0
    for _ in 0 ..< task.count:
      c += check(make(task.depth))
    w.sums[][task.slot] += c

proc threadCount(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = max(1, countProcessors())

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 21
  let nt = threadCount()
  let minDepth = 4
  let maxDepth = max(minDepth + 2, n)
  let stretch = maxDepth + 1
  let nd = (maxDepth - minDepth) div 2 + 1

  var tasks = @[Task(depth: stretch, count: 1, slot: 0)]
  for k in countdown(nd - 1, 0):
    let d = minDepth + 2 * k
    let it = 1 shl (maxDepth - d + minDepth)
    let size = max(1, it div (8 * nt))
    var done = 0
    while done < it:
      tasks.add Task(depth: d, count: min(size, it - done), slot: 1 + k)
      done += size
  var next: Atomic[int]
  var sums = newSeq[seq[int]](nt)
  for w in 0 ..< nt: sums[w] = newSeq[int](1 + nd)

  var running = newSeq[Thread[Worker]](nt - 1)
  for w in 1 ..< nt:
    createThread(running[w - 1], work, Worker(tasks: addr tasks, next: addr next, sums: addr sums[w]))
  let longLived = make(maxDepth)
  let longLivedCheck = check(longLived)
  work(Worker(tasks: addr tasks, next: addr next, sums: addr sums[0]))
  joinThreads(running)

  var total = newSeq[int](1 + nd)
  for s in sums:
    for slot in 0 .. nd: total[slot] += s[slot]
  echo "stretch tree of depth ", stretch, "\t check: ", total[0]
  for k in 0 ..< nd:
    let d = minDepth + 2 * k
    let it = 1 shl (maxDepth - d + minDepth)
    echo it, "\t trees of depth ", d, "\t check: ", total[1 + k]
  echo "long lived tree of depth ", maxDepth, "\t check: ", longLivedCheck

main()
