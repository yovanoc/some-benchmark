# fannkuch-redux, multithreaded, the plain algorithm of the multi-thread table (see
# multi/README.md): the n! permutations, in the counting order of the single-thread program,
# split into BENCH_CPU contiguous blocks of indices, one thread (std/typedthreads) per block; each
# thread rebuilds the generator state at the start of its block (factorial number system).

import std/[cpuinfo, os, strutils, typedthreads]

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

proc threads(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = countProcessors()

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 11
  let nt = threads()
  var total = 1'i64
  for i in 2 .. n: total *= i
  var checksums = newSeq[int64](nt)
  var flips = newSeq[int32](nt)
  var running = newSeq[Thread[Job]](nt)
  for t in 0 ..< nt:
    createThread(running[t], blockRun, Job(n: n, first: total * t div nt, last: total * (t + 1) div nt,
      checksum: addr checksums[t], maxFlips: addr flips[t]))
  joinThreads(running)
  var checksum = 0'i64
  var maxFlips = 0'i32
  for t in 0 ..< nt:
    checksum += checksums[t]
    maxFlips = max(maxFlips, flips[t])
  stdout.write($checksum & "\nPfannkuchen(" & $n & ") = " & $maxFlips & "\n")

main()
