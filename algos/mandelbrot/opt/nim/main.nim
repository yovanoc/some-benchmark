# mandelbrot, langage pur, opt (SPEC.md, annex A.8 and §5.4): the single algorithm (each pixel
# iterated on its own in scalar 64-bit floating point, at most 50 iterations, escape test after
# each one, 8 pixels per byte) on standard threads with a dynamic split (§5.4, family 1): the
# image, kept in memory (a seq reached through a pointer, its bounds checks kept), is cut into
# 64 * T blocks of contiguous rows, and T = BENCH_CPU threads (default: the logical processors;
# std/typedthreads, created then joined) take them one at a time from an atomic counter
# (std/atomics), so the heavy rows across the middle of the set are shared out instead of falling
# to the middle blocks of the multi's static split. The main thread then writes the image row by
# row through stdout (a File, buffered by the C library), as the single does. No FMA:
# -ffp-contract=off in nimflags.

import std/[atomics, cpuinfo, os, strutils, typedthreads]

const Iterations = 50

type Work = object
  n, blocks: int
  next: ptr Atomic[int]
  image: ptr seq[uint8]

proc rows(n, first, last: int, image: ptr seq[uint8]) =
  let rowBytes = (n + 7) div 8
  let inv = 2.0 / float64(n)
  for y in first ..< last:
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
        image[][k] = image[][k] or (0x80'u8 shr (x mod 8))

proc worker(w: Work) {.thread.} =
  ## Takes blocks of rows from the shared counter until none is left.
  while true:
    let b = w.next[].fetchAdd(1, moRelaxed)
    if b >= w.blocks: break
    rows(w.n, w.n * b div w.blocks, w.n * (b + 1) div w.blocks, w.image)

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
  let rowBytes = (n + 7) div 8
  var image = newSeq[uint8](n * rowBytes)
  var next: Atomic[int]
  var running = newSeq[Thread[Work]](nt)
  for t in 0 ..< nt:
    createThread(running[t], worker,
      Work(n: n, blocks: 64 * nt, next: addr next, image: addr image))
  joinThreads(running)
  stdout.write("P4\n", n, " ", n, "\n")
  for y in 0 ..< n:
    discard stdout.writeBytes(image, y * rowBytes, rowBytes)

main()
