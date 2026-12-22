# mandelbrot, langage pur, multi (SPEC.md, annex A.8): the single algorithm (each pixel iterated on
# its own in scalar 64-bit floating point, at most 50 iterations, escape test after each one, 8
# pixels per byte) with the rows split into T = BENCH_CPU (default: the logical processors) static
# contiguous blocks: thread t (std/typedthreads, created then joined) computes rows n*t/T to
# n*(t+1)/T - 1 straight into the image kept in memory (a seq reached through a pointer, its
# bounds checks kept), which the main thread then writes at once after the header. No FMA:
# -ffp-contract=off in nimflags.

import std/[cpuinfo, os, strutils, typedthreads]

const Iterations = 50

type Job = object
  n, first, last: int
  image: ptr seq[uint8]

proc rows(job: Job) {.thread.} =
  let n = job.n
  let rowBytes = (n + 7) div 8
  let inv = 2.0 / float64(n)
  for y in job.first ..< job.last:
    let ci = float64(y) * inv - 1.0
    for x in 0 ..< n:
      let cr = float64(x) * inv - 1.5
      var zr, zi, tr, ti = 0.0
      var i = 0
      while i < Iterations and tr + ti <= 4.0:
        zi = 2.0 * zr * zi + ci
        zr = tr - ti + cr
        tr = zr * zr
        ti = zi * zi
        inc i
      if tr + ti <= 4.0:
        let k = y * rowBytes + x div 8
        job.image[][k] = job.image[][k] or (0x80'u8 shr (x mod 8))

proc threadCount(): int =
  ## BENCH_CPU when it holds a positive integer, else the logical processors.
  try:
    result = parseInt(getEnv("BENCH_CPU"))
  except ValueError:
    result = 0
  if result <= 0:
    result = max(countProcessors(), 1)

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 200
  let nt = threadCount()
  var image = newSeq[uint8](n * ((n + 7) div 8))
  var running = newSeq[Thread[Job]](nt)
  for t in 0 ..< nt:
    createThread(running[t], rows,
      Job(n: n, first: n * t div nt, last: n * (t + 1) div nt, image: addr image))
  joinThreads(running)
  stdout.write("P4\n", n, " ", n, "\n")
  discard stdout.writeBytes(image, 0, image.len)

main()
