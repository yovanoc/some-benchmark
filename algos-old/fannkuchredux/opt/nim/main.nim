# fannkuch-redux, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table, the
# n! permutations, in the counting order of the single-thread program, cut into 16 blocks of
# indices per thread, taken by BENCH_CPU threads (std/typedthreads) from an atomic counter
# (dynamic chunks); each block rebuilds the generator state at its start (factorial number system).

import std/[atomics, cpuinfo, os, strutils, typedthreads]

type Job = object
  n: int
  first, last: int64
  checksum: ptr int64
  maxFlips: ptr int32

proc blockRun(job: Job) {.thread.} =
  let n = job.n
  var checksum = 0'i64
  var maxFlips = 0'i32
  if job.first < job.last:
    var perm, perm1, count: array[16, int32]
    for i in 0 ..< n: perm1[i] = int32(i)
    var idx = job.first
    var f = 1'i64
    for i in 1 ..< n: f *= i
    for i in countdown(n - 1, 1):
      let d = idx div f
      idx = idx mod f
      count[i] = int32(i + 1) - int32(d)
      for _ in 0 ..< d:
        let p0 = perm1[0]
        for j in 0 ..< i: perm1[j] = perm1[j + 1]
        perm1[i] = p0
      f = f div i
    var r = 1
    var p = job.first
    while true:
      for i in 0 ..< n: perm[i] = perm1[i]
      var flips = 0'i32
      var k = perm[0]
      while k != 0:
        let k2 = (k + 1) shr 1
        for i in 0'i32 ..< k2:
          swap(perm[i], perm[k - i])
        inc flips
        k = perm[0]
      if flips > maxFlips: maxFlips = flips
      checksum += (if p mod 2 == 0: int64(flips) else: -int64(flips))
      if p + 1 == job.last: break
      while true:
        let p0 = perm1[0]
        for i in 0 ..< r: perm1[i] = perm1[i + 1]
        perm1[r] = p0
        dec count[r]
        if count[r] > 0: break
        inc r
      while r != 1:
        count[r - 1] = int32(r)
        dec r
      inc p
  job.checksum[] = checksum
  job.maxFlips[] = maxFlips

type Worker = object
  n: int
  total, blocks: int64
  next: ptr Atomic[int64]
  checksums: ptr seq[int64]
  flips: ptr seq[int32]

proc work(w: Worker) {.thread.} =
  while true:
    let b = w.next[].fetchAdd(1, moRelaxed)
    if b >= w.blocks: break
    blockRun(Job(n: w.n, first: w.total * b div w.blocks, last: w.total * (b + 1) div w.blocks,
      checksum: addr w.checksums[][b], maxFlips: addr w.flips[][b]))

proc threads(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = countProcessors()

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 11
  let nt = threads()
  var total = 1'i64
  for i in 2 .. n: total *= i
  let blocks = int64(nt * 16)
  var checksums = newSeq[int64](blocks)
  var flips = newSeq[int32](blocks)
  var next: Atomic[int64]
  next.store(0)
  var running = newSeq[Thread[Worker]](nt)
  for t in 0 ..< nt:
    createThread(running[t], work, Worker(n: n, total: total, blocks: blocks, next: addr next,
      checksums: addr checksums, flips: addr flips))
  joinThreads(running)
  var checksum = 0'i64
  var maxFlips = 0'i32
  for b in 0 ..< blocks:
    checksum += checksums[b]
    maxFlips = max(maxFlips, flips[b])
  stdout.write($checksum & "\nPfannkuchen(" & $n & ") = " & $maxFlips & "\n")

main()
