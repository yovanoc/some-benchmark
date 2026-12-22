# fannkuch-redux, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
# permutations in counting order of single/c/main.c, each one copied and flipped
# element by element; no vector, no shuffle table, no packed integer.

import std/[os, strutils]

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 11
  var perm, perm1, count: array[16, int32]
  var maxFlips, checksum, permCount: int32
  var r = n
  for i in 0 ..< n: perm1[i] = int32(i)
  while true:
    while r != 1:
      count[r - 1] = int32(r)
      dec r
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
    checksum += (if permCount mod 2 == 0: flips else: -flips)
    while true:
      if r == n:
        stdout.write($checksum & "\nPfannkuchen(" & $n & ") = " & $maxFlips & "\n")
        return
      let p0 = perm1[0]
      for i in 0 ..< r: perm1[i] = perm1[i + 1]
      perm1[r] = p0
      dec count[r]
      if count[r] > 0: break
      inc r
    inc permCount

main()
