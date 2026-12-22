# spectral-norm, single table (SPEC.md, annex A.13), one thread: 10 rounds of v = AᵗA·u, u = AᵗA·v,
# with A(i, j) = 1 / ((i+j)(i+j+1)/2 + i + 1), the denominator computed in integers then divided
# for each element (no cached matrix, no approximate reciprocal), and one scalar sum per row in the
# order j = 0 … n-1; then sqrt(u·v / v·v), each dot product a single sum in index order, printed
# with 9 decimals.

import std/[math, os, strutils]

proc a(i, j: int): float64 =
  1.0 / float64((i + j) * (i + j + 1) div 2 + i + 1)

proc av(v: seq[float64], output: var seq[float64]) =
  let n = v.len
  for i in 0 ..< n:
    var s = 0.0
    for j in 0 ..< n:
      s += a(i, j) * v[j]
    output[i] = s

proc atv(v: seq[float64], output: var seq[float64]) =
  let n = v.len
  for i in 0 ..< n:
    var s = 0.0
    for j in 0 ..< n:
      s += a(j, i) * v[j]
    output[i] = s

proc atav(v: seq[float64], output, tmp: var seq[float64]) =
  av(v, tmp)
  atv(tmp, output)

let n = if paramCount() > 0: parseInt(paramStr(1)) else: 5500
var u = newSeq[float64](n)
var v = newSeq[float64](n)
var tmp = newSeq[float64](n)
for x in u.mitems: x = 1.0
for _ in 0 ..< 10:
  atav(u, v, tmp)
  atav(v, u, tmp)
var vbv = 0.0
var vv = 0.0
for i in 0 ..< n:
  vbv += u[i] * v[i]
  vv += v[i] * v[i]
echo formatFloat(sqrt(vbv / vv), ffDecimal, 9) # snprintf("%#.*f"): exact rounding, SPEC.md §4.7
