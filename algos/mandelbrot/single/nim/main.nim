# mandelbrot, langage pur, single (SPEC.md, annex A.8): an n x n bitmap of the Mandelbrot set,
# written as a binary PBM. Each pixel c = (x * inv - 1.5, y * inv - 1.0), inv = 2 / n, is iterated
# on its own in scalar 64-bit floating point, z = z^2 + c from z = 0, at most 50 times, with the
# escape test after each iteration; a pixel still inside sets its bit in the row (leftmost pixel in
# the most significant bit). One thread; each row goes through stdout (a File, buffered by the C
# library with its default buffer) as soon as it is computed. No FMA: -ffp-contract=off in nimflags.

import std/[os, strutils]

const Iterations = 50

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 200
  let rowBytes = (n + 7) div 8
  let inv = 2.0 / float64(n)
  var row = newSeq[uint8](rowBytes)
  stdout.write("P4\n", n, " ", n, "\n")
  for y in 0 ..< n:
    let ci = float64(y) * inv - 1.0
    for b in row.mitems: b = 0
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
        row[x div 8] = row[x div 8] or (0x80'u8 shr (x mod 8))
    discard stdout.writeBytes(row, 0, rowBytes)

main()
