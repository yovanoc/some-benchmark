# mandelbrot, optimized table (see SPEC.md, section 5.4), the multi-thread algorithm: the single-thread
# algorithm on blocks of contiguous rows (64 per thread) taken dynamically by BENCH_CPU threads
# (std/typedthreads) from an atomic counter, the image kept in memory and written once all the
# threads are joined.

import std/[atomics, cpuinfo, os, strutils, typedthreads]

const Iterations = 50

type Job = object
  n, first, last: int
  image: ptr UncheckedArray[uint8]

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
        job.image[k] = job.image[k] or uint8(0x80 shr (x mod 8))

type Worker = object
  n, blocks: int
  next: ptr Atomic[int]
  image: ptr UncheckedArray[uint8]

proc work(w: Worker) {.thread.} =
  ## Takes blocks of rows from the shared counter until none is left.
  while true:
    let b = w.next[].fetchAdd(1, moRelaxed)
    if b >= w.blocks: break
    rows(Job(n: w.n, first: w.n * b div w.blocks, last: w.n * (b + 1) div w.blocks, image: w.image))

proc threads(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = countProcessors()

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 200
  let nt = threads()
  var image = newSeq[uint8]((n + 7) div 8 * n)
  var next: Atomic[int]
  next.store(0)
  var running = newSeq[Thread[Worker]](nt)
  for t in 0 ..< nt:
    createThread(running[t], work, Worker(n: n, blocks: 64 * nt, next: addr next,
      image: cast[ptr UncheckedArray[uint8]](addr image[0])))
  joinThreads(running)
  stdout.write("P4\n" & $n & " " & $n & "\n")
  discard stdout.writeBuffer(addr image[0], image.len)

main()
