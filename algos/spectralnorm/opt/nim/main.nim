# spectral-norm, opt (SPEC.md, §5.4 and annex A.13): a copy of the multi program. The one family 1
# gain open to it, threads created once and a barrier between the 40 products, needs a barrier from
# the standard library, and Nim's has none (a barrier made of a std/locks lock and condition
# variable is written by hand); A(i, j) is already inlined by the compiler (family 4): see
# JOURNAL.md, opt table. The multi's description follows.
#
# spectral-norm, multi table (SPEC.md, annex A.13): the single's algorithm (A(i, j) divided for each
# element, one scalar sum per row in the order j = 0 … n-1), with each of the 40 matrix-vector
# products split into T = BENCH_CPU blocks of contiguous rows [n*t/T, n*(t+1)/T), one thread
# (std/typedthreads) per block, created then joined for every product. The threads reach the vectors
# through pointers to their seqs (ORC's shared heap), so indexing keeps its bounds checks. The dot
# products and the output are computed on the main thread as in the single, so the result does not
# depend on T.

import std/[cpuinfo, math, os, strutils, typedthreads]

type Job = object
  n, first, last: int
  transposed: bool
  v, output: ptr seq[float64]

proc a(i, j: int): float64 =
  1.0 / float64((i + j) * (i + j + 1) div 2 + i + 1)

# Rows first ..< last of A·v (Aᵗ·v if transposed).
proc rows(job: Job) {.thread.} =
  for i in job.first ..< job.last:
    var s = 0.0
    for j in 0 ..< job.n:
      s += (if job.transposed: a(j, i) else: a(i, j)) * job.v[][j]
    job.output[][i] = s

# T: BENCH_CPU when it holds a positive integer, else the number of logical processors.
proc threadCount(): int =
  try:
    result = parseInt(getEnv("BENCH_CPU"))
  except ValueError:
    result = 0
  if result <= 0:
    result = max(countProcessors(), 1)

proc product(nt: int, v, output: var seq[float64], transposed: bool) =
  let n = v.len
  var running = newSeq[Thread[Job]](nt)
  for t in 0 ..< nt:
    createThread(running[t], rows, Job(n: n, first: n * t div nt, last: n * (t + 1) div nt,
      transposed: transposed, v: addr v, output: addr output))
  joinThreads(running)

let n = if paramCount() > 0: parseInt(paramStr(1)) else: 5500
let nt = threadCount()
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
echo formatFloat(sqrt(vbv / vv), ffDecimal, 9) # snprintf("%#.*f"): exact rounding, SPEC.md §4.7
