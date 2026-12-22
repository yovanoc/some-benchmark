# spectral-norm, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table, each
# matrix-vector product split into BENCH_CPU blocks of contiguous rows, one thread
# (std/typedthreads) per block, created then joined for every product. The language has no thread
# pool to offer here beyond what the multi-thread program uses, and the rows all cost the same: the
# program is the one of the multi-thread table.

import std/[cpuinfo, math, os, strutils, typedthreads]

type Job = object
  n, first, last: int
  transposed: bool
  v, output: ptr UncheckedArray[float64]

proc a(i, j: int): float64 {.inline.} =
  1.0 / float64((i + j) * (i + j + 1) div 2 + i + 1)

proc rows(job: Job) {.thread.} =
  for i in job.first ..< job.last:
    var s = 0.0
    for j in 0 ..< job.n:
      s += (if job.transposed: a(j, i) else: a(i, j)) * job.v[j]
    job.output[i] = s

proc threads(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = countProcessors()

proc product(nt: int, v, output: var seq[float64], transposed: bool) =
  let n = v.len
  var running = newSeq[Thread[Job]](nt)
  for t in 0 ..< nt:
    createThread(running[t], rows, Job(n: n, first: n * t div nt, last: n * (t + 1) div nt,
      transposed: transposed, v: cast[ptr UncheckedArray[float64]](addr v[0]),
      output: cast[ptr UncheckedArray[float64]](addr output[0])))
  joinThreads(running)

let n = if paramCount() > 0: parseInt(paramStr(1)) else: 5500
let nt = threads()
var u = newSeq[float64](n)
var v = newSeq[float64](n)
var tmp = newSeq[float64](n)
for x in u.mitems: x = 1.0
for _ in 0 ..< 10:
  product(nt, u, tmp, false)
  product(nt, tmp, v, true)
  product(nt, v, tmp, false)
  product(nt, tmp, u, true)
var vbv = 0.0
var vv = 0.0
for i in 0 ..< n:
  vbv += u[i] * v[i]
  vv += v[i] * v[i]
stdout.write(formatFloat(sqrt(vbv / vv), ffDecimal, 9) & "\n")
