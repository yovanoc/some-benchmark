# fannkuch-redux, opt table (SPEC.md §5.4, annex A.3): a copy of the multi program, as §5.4
# allows when no family gains 3 %; the trials and their measurements are in JOURNAL.md. Blocks
# of permutations taken one by one from an atomic counter (family 1) took 0.986 × the multi's
# time on the bench machine: every permutation costs about the same, so the multi's static
# split is already balanced. n is read at run time (family 2), the arrays are already local
# values of a primitive type (families 3, 5 and 6), and nothing is allocated per permutation
# (family 7). The multi's description follows.
#
# fannkuch-redux, multi table (SPEC.md, annex A.3): the single's algorithm, with the n! permutations
# numbered in its counting order and split into T = BENCH_CPU contiguous blocks of indices
# [n!*t/T, n!*(t+1)/T) (64-bit bounds), one thread per block (std/typedthreads), created once and
# joined. Each thread rebuilds the generator state at the first index of its block (factorial
# number system), then flips each permutation element by element as the single does; the sign of a
# permutation's flips in the checksum follows its global index. The checksums are added and the
# maximums combined on the main thread.

import std/[cpuinfo, os, strutils, typedthreads]

type
  Totals = object
    checksum: int64
    maxFlips: int32
  Job = object
    n: int
    first, last: int64
    res: Totals

proc bloc(n: int; first, last: int64): Totals =
  ## bloc(first, last) of the annex: the permutations of indices first .. last-1.
  if first >= last: return
  var perm, perm1, count: array[16, int32]
  for i in 0 ..< n: perm1[i] = int32(i)
  var idx = first
  var f = 1'i64
  for i in 1 ..< n: f *= int64(i)
  for i in countdown(n - 1, 1):
    let d = int(idx div f)
    idx = idx mod f
    count[i] = int32(i + 1 - d)
    for _ in 1 .. d:
      let p0 = perm1[0]
      for j in 0 ..< i: perm1[j] = perm1[j + 1]
      perm1[i] = p0
    f = f div int64(i)
  var r = 1
  var p = first
  while true:
    for i in 0 ..< n: perm[i] = perm1[i]
    var flips = 0'i32
    var k = int(perm[0])
    while k != 0:
      for i in 0 ..< (k + 1) div 2:
        swap(perm[i], perm[k - i])
      inc flips
      k = int(perm[0])
    result.maxFlips = max(result.maxFlips, flips)
    result.checksum += (if p mod 2 == 0: int64(flips) else: -int64(flips))
    if p + 1 == last: return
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

proc run(job: ptr Job) {.thread.} =
  job.res = bloc(job.n, job.first, job.last)

proc threadCount(): int =
  ## T of the annex: BENCH_CPU when it holds a positive integer, else the logical processors.
  try:
    result = parseInt(getEnv("BENCH_CPU"))
  except ValueError:
    result = 0
  if result <= 0: result = max(1, countProcessors())

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 11
  let nt = threadCount()
  var total = 1'i64
  for i in 2 .. n: total *= int64(i)
  var jobs = newSeq[Job](nt)
  var running = newSeq[Thread[ptr Job]](nt)
  for t in 0 ..< nt:
    jobs[t] = Job(n: n, first: total * int64(t) div int64(nt), last: total * int64(t + 1) div int64(nt))
    createThread(running[t], run, addr jobs[t])
  joinThreads(running)
  var checksum = 0'i64
  var maxFlips = 0'i32
  for job in jobs:
    checksum += job.res.checksum
    maxFlips = max(maxFlips, job.res.maxFlips)
  stdout.write($checksum & "\nPfannkuchen(" & $n & ") = " & $maxFlips & "\n")

main()
