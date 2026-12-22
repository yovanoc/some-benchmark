# fannkuch-redux, single table (SPEC.md, annex A.3), one thread: the n! permutations of 0..n-1 in
# the counting order of the annex (perm1 rotated by the counters count), one by one; each is copied
# into perm and its prefix perm[0..k], k = perm[0], reversed element by element until perm[0] is 0.
# Prints the checksum (flips added for even permutation indices, subtracted for odd ones) and the
# maximum number of flips.

import std/[os, strutils]

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 11
  var perm, perm1, count: array[16, int32]
  var maxFlips, checksum: int32
  var permCount = 0
  var r = n
  for i in 0 ..< n: perm1[i] = int32(i)
  while true:
    while r != 1:
      count[r - 1] = int32(r)
      dec r
    for i in 0 ..< n: perm[i] = perm1[i]
    var flips = 0'i32
    var k = int(perm[0])
    while k != 0:
      for i in 0 ..< (k + 1) div 2:
        swap(perm[i], perm[k - i])
      inc flips
      k = int(perm[0])
    maxFlips = max(maxFlips, flips)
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
