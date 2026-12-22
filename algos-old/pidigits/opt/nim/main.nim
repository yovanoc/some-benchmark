# pidigits, optimized table (see SPEC.md, section 5.4): the program of the single-thread table, since no
# feature of the optimized table applies to this sequential computation; as there (see
# single/README.md): the spigot of Gibbons (num, acc, den), one term per step and one digit test
# with two divisions, with the multiprecision arithmetic written here: magnitudes in 32-bit limbs
# (base 2^32, least significant first) in a growable array plus a sign for acc, 64-bit
# intermediate products, schoolbook operations, Knuth's algorithm D for the long division.
# Not verified: written without the Nim toolchain (nim is not installed here).

import std/[bitops, os, strutils]

type Big = object
  ## A natural number: d least significant limb first, no leading zero limb, empty for zero.
  d: seq[uint32]
  neg: bool ## sign, used by acc only

template lo(x: uint64): uint32 = uint32(x and 0xFFFF_FFFF'u64)

proc small(v: uint32): Big =
  if v != 0: result.d = @[v]

proc trim(x: var Big) =
  var n = x.d.len
  while n > 0 and x.d[n - 1] == 0: dec n
  x.d.setLen(n)

proc cmp(a, b: Big): int =
  if a.d.len != b.d.len: return (if a.d.len < b.d.len: -1 else: 1)
  for i in countdown(a.d.len - 1, 0):
    if a.d[i] != b.d[i]: return (if a.d[i] < b.d[i]: -1 else: 1)
  0

proc add(x: var Big, y: Big) =
  ## x += y (x and y distinct)
  let xn = x.d.len
  let yn = y.d.len
  let n = max(xn, yn)
  x.d.setLen(n + 1)
  var carry = 0'u64
  for i in 0 ..< n:
    var s = carry + uint64(x.d[i])
    if i < yn: s += uint64(y.d[i])
    x.d[i] = lo(s)
    carry = s shr 32
  x.d[n] = lo(carry)
  x.trim()

proc sub(x: var Big, y: Big) =
  ## x -= y, x >= y
  let yn = y.d.len
  var borrow = 0'u64
  for i in 0 ..< x.d.len:
    var t = uint64(x.d[i]) - borrow
    if i < yn: t -= uint64(y.d[i])
    x.d[i] = lo(t)
    borrow = t shr 63
  x.trim()

proc rsub(x: var Big, y: Big) =
  ## x = y - x, y >= x
  let xn = x.d.len
  x.d.setLen(y.d.len)
  var borrow = 0'u64
  for i in 0 ..< y.d.len:
    var t = uint64(y.d[i]) - borrow
    if i < xn: t -= uint64(x.d[i])
    x.d[i] = lo(t)
    borrow = t shr 63
  x.trim()

proc addSigned(x: var Big, y: Big, yneg: bool) =
  ## (x, x.neg) += (y, yneg): signed addition of magnitude and sign
  if x.neg == yneg: x.add(y)
  elif cmp(x, y) >= 0: x.sub(y)
  else:
    x.rsub(y)
    x.neg = yneg
  if x.d.len == 0: x.neg = false

proc mulSmallFrom(x: var Big, a: Big, m: uint32) =
  ## x = a * m (x and a distinct)
  let n = a.d.len
  x.d.setLen(n + 1)
  var carry = 0'u64
  for i in 0 ..< n:
    let p = uint64(a.d[i]) * uint64(m) + carry
    x.d[i] = lo(p)
    carry = p shr 32
  x.d[n] = lo(carry)
  x.trim()
proc mulSmall(x: var Big, m: uint32) =
  ## x *= m
  var carry = 0'u64
  for i in 0 ..< x.d.len:
    let p = uint64(x.d[i]) * uint64(m) + carry
    x.d[i] = lo(p)
    carry = p shr 32
  x.d.add(lo(carry))
  x.trim()

proc divSmall(x: var Big, m: uint32): uint32 {.discardable.} =
  ## x = x div m, returns x mod m
  var rem = 0'u64
  for i in countdown(x.d.len - 1, 0):
    let cur = rem shl 32 or uint64(x.d[i])
    x.d[i] = lo(cur div uint64(m))
    rem = cur mod uint64(m)
  x.trim()
  uint32(rem)

proc divide(a, b: Big): Big =
  ## a div b (truncated), Knuth's algorithm D.
  if b.d.len == 1:
    result = a
    result.divSmall(b.d[0])
    return
  if cmp(a, b) < 0: return
  let m = a.d.len
  let n = b.d.len
  let s = countLeadingZeroBits(b.d[n - 1])
  var vn = newSeq[uint32](n)
  var un = newSeq[uint32](m + 1)
  for i in countdown(n - 1, 1):
    vn[i] = lo(uint64(b.d[i]) shl s or uint64(b.d[i - 1]) shr (32 - s))
  vn[0] = lo(uint64(b.d[0]) shl s)
  un[m] = lo(uint64(a.d[m - 1]) shr (32 - s))
  for i in countdown(m - 1, 1):
    un[i] = lo(uint64(a.d[i]) shl s or uint64(a.d[i - 1]) shr (32 - s))
  un[0] = lo(uint64(a.d[0]) shl s)
  result.d = newSeq[uint32](m - n + 1)
  let vtop = uint64(vn[n - 1])
  let vnext = uint64(vn[n - 2])
  for j in countdown(m - n, 0):
    let num = uint64(un[j + n]) shl 32 or uint64(un[j + n - 1])
    var qhat = num div vtop
    var rhat = num mod vtop
    while (qhat shr 32) != 0 or qhat * vnext > (rhat shl 32 or uint64(un[j + n - 2])):
      dec qhat
      rhat += vtop
      if (rhat shr 32) != 0: break
    var carry, borrow = 0'u64
    for i in 0 ..< n:
      let p = qhat * uint64(vn[i]) + carry
      carry = p shr 32
      let t = uint64(un[i + j]) - (p and 0xFFFF_FFFF'u64) - borrow
      un[i + j] = lo(t)
      borrow = t shr 63
    let t = uint64(un[j + n]) - carry - borrow
    un[j + n] = lo(t)
    if (t shr 63) != 0: # qhat was one too large: add the divisor back
      dec qhat
      carry = 0
      for i in 0 ..< n:
        let u = uint64(un[i + j]) + uint64(vn[i]) + carry
        un[i + j] = lo(u)
        carry = u shr 32
      un[j + n] = lo(uint64(un[j + n]) + carry)
    result.d[j] = lo(qhat)
  result.trim()

let n = if paramCount() > 0: parseInt(paramStr(1)) else: 27
var num = small(1)
var acc = small(0)
var den = small(1)
var d3, d4, t: Big
var line = newString(10)
var i = 0
var k = 0'u32
var output = ""
while i < n:
  inc k
  let k2 = 2 * k + 1
  t.mulSmallFrom(num, 2)       # acc = (acc + 2 num) * k2
  acc.addSigned(t, false)
  acc.mulSmall(k2)
  den.mulSmall(k2)             # den = den * k2
  num.mulSmall(k)              # num = num * k
  if acc.neg or cmp(num, acc) > 0: continue
  d3.mulSmallFrom(num, 3)      # d3 = (3 num + acc) / den
  d3.add(acc)
  d3 = divide(d3, den)
  d4.mulSmallFrom(num, 4)      # d4 = (4 num + acc) / den
  d4.add(acc)
  d4 = divide(d4, den)
  if cmp(d3, d4) != 0: continue
  let digit = if d3.d.len > 0: d3.d[0] else: 0'u32
  line[i mod 10] = char(ord('0') + int(digit))
  inc i
  if i mod 10 == 0: output.add(line & "\t:" & $i & "\n")
  t.mulSmallFrom(den, digit)   # acc = (acc - digit den) * 10
  acc.addSigned(t, true)
  acc.mulSmall(10)
  num.mulSmall(10)             # num = num * 10
if i mod 10 != 0:
  for j in i mod 10 ..< 10: line[j] = ' '
  output.add(line & "\t:" & $i & "\n")
stdout.write(output)
