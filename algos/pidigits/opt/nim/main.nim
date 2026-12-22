# pidigits, opt (SPEC.md, §5.4 and annex A.10): a copy of the single program. The spigot is
# sequential, each term needing the previous one, and no family of §5.4 is expected to win 3 % on
# it: see JOURNAL.md, opt table. The single's description follows.
#
# pidigits, single (SPEC.md, annex A.10): Gibbons' spigot on multiprecision integers. For each term
# k: acc = (acc + 2 * num) * (2k + 1), den = den * (2k + 1), num = num * k; when num <= acc, two
# long divisions d3 = (3 * num + acc) / den and d4 = (4 * num + acc) / den; when they agree, d3 is
# the next digit, printed (10 a line, then a tab and the count) and taken out:
# acc = (acc - d3 * den) * 10, num = num * 10.
# The arithmetic is written here: magnitudes in 32-bit limbs in base 2^32, least significant first,
# no leading zero limb, in an array that at least doubles when it runs out of room, plus a sign
# that only acc uses; the six numbers acc, num, den, t, d3 and d4 are created once and every
# operation writes its result into the array of its variable; 64-bit intermediate products and
# carries; one-pass addition and subtraction, multiplication by a one-limb number; Knuth's
# algorithm D for the long division, whose normalized copies are the only arrays allocated in the
# loop.
# Not verified: written without the Nim toolchain.

import std/[bitops, os, strutils]

type Big = object
  ## An integer: magnitude d[0 ..< n] least significant limb first, d[n - 1] != 0, n = 0 for zero,
  ## in d.len allocated limbs; a sign (zero is positive).
  d: seq[uint32]
  n: int
  neg: bool

# The low 32 bits, masked so that the conversion never needs a range check.
template lo(x: uint64): uint32 = uint32(x and 0xFFFF_FFFF'u64)

proc reserve(x: var Big, size: int) =
  ## Room for size limbs: the array at least doubles.
  if size > x.d.len: x.d.setLen(max(size, 2 * x.d.len))

proc trim(x: var Big) =
  while x.n > 0 and x.d[x.n - 1] == 0: dec x.n

proc push(x: var Big, v: uint32) =
  x.reserve(x.n + 1)
  x.d[x.n] = v
  inc x.n

proc small(v: uint32): Big =
  result.push(v)
  result.trim()

proc cmpAbs(a, b: Big): int =
  ## Magnitudes: number of limbs, then limbs from the most significant.
  if a.n != b.n: return (if a.n < b.n: -1 else: 1)
  for i in countdown(a.n - 1, 0):
    if a.d[i] != b.d[i]: return (if a.d[i] < b.d[i]: -1 else: 1)
  return 0

proc cmp(a, b: Big): int =
  ## Sign, then magnitudes.
  if a.neg != b.neg: return (if a.neg: -1 else: 1)
  return (if a.neg: cmpAbs(b, a) else: cmpAbs(a, b))

proc addAbs(x: var Big, y: Big) =
  ## |x| = |x| + |y|: one pass, carry propagated.
  if x.n < y.n:
    x.reserve(y.n)
    for i in x.n ..< y.n: x.d[i] = 0
    x.n = y.n
  var carry = 0'u64
  for i in 0 ..< y.n:
    let s = uint64(x.d[i]) + uint64(y.d[i]) + carry
    x.d[i] = lo(s)
    carry = s shr 32
  for i in y.n ..< x.n:
    let s = uint64(x.d[i]) + carry
    x.d[i] = lo(s)
    carry = s shr 32
  if carry != 0: x.push(lo(carry))

proc subAbs(x: var Big, y: Big) =
  ## |x| = |x| - |y|, |x| >= |y|: one pass, borrow propagated (unsigned arithmetic wraps).
  var borrow = 0'u64
  for i in 0 ..< y.n:
    let t = uint64(x.d[i]) - uint64(y.d[i]) - borrow
    x.d[i] = lo(t)
    borrow = t shr 63
  for i in y.n ..< x.n:
    let t = uint64(x.d[i]) - borrow
    x.d[i] = lo(t)
    borrow = t shr 63
  x.trim()

proc rsubAbs(x: var Big, y: Big) =
  ## |x| = |y| - |x|, |y| >= |x|: one pass, borrow propagated.
  x.reserve(y.n)
  for i in x.n ..< y.n: x.d[i] = 0
  x.n = y.n
  var borrow = 0'u64
  for i in 0 ..< y.n:
    let t = uint64(y.d[i]) - uint64(x.d[i]) - borrow
    x.d[i] = lo(t)
    borrow = t shr 63
  x.trim()

proc addSigned(x: var Big, y: Big, yneg: bool) =
  ## x = x + y (yneg false) or x - y (yneg true), y >= 0: equal signs add the magnitudes, else the
  ## smaller magnitude is subtracted from the larger, which gives its sign.
  if x.neg == yneg:
    x.addAbs(y)
  elif cmpAbs(x, y) >= 0:
    x.subAbs(y)
  else:
    x.rsubAbs(y)
    x.neg = yneg
  if x.n == 0: x.neg = false

proc mulFrom(x: var Big, a: Big, m: uint32) =
  ## x = a * m, a >= 0, x other than a: one pass, 64-bit carry.
  x.reserve(a.n)
  x.n = a.n
  var carry = 0'u64
  for i in 0 ..< a.n:
    let p = uint64(a.d[i]) * uint64(m) + carry
    x.d[i] = lo(p)
    carry = p shr 32
  if carry != 0: x.push(lo(carry))
  x.trim() # m = 0

proc mulSmall(x: var Big, m: uint32) =
  ## x = x * m: one pass, 64-bit carry; the sign stays.
  var carry = 0'u64
  for i in 0 ..< x.n:
    let p = uint64(x.d[i]) * uint64(m) + carry
    x.d[i] = lo(p)
    carry = p shr 32
  if carry != 0: x.push(lo(carry))
  x.trim() # m = 0

proc divSmall(x: var Big, m: uint32) =
  ## x = x / m, x >= 0: one pass from the most significant limb.
  var rem = 0'u64
  for i in countdown(x.n - 1, 0):
    let cur = rem shl 32 or uint64(x.d[i])
    x.d[i] = lo(cur div uint64(m))
    rem = cur mod uint64(m)
  x.trim()

proc divide(x: var Big, b: Big) =
  ## x = x / b, x >= 0 and b > 0, truncated: 0 if x < b, divSmall if b has one limb, else Knuth's
  ## algorithm D (TAOCP vol. 2, 4.3.1) in base 2^32 on copies of x and b shifted left until the top
  ## bit of b is set, the quotient written into x's array.
  if cmp(x, b) < 0:
    x.n = 0
    return
  if b.n == 1:
    x.divSmall(b.d[0])
    return
  let m = x.n
  let n = b.n
  let s = countLeadingZeroBits(b.d[n - 1]) # b.d[n - 1] != 0
  # The 64-bit shift by 32 - s gives 0 where a 32-bit shift by 32 (s = 0) would not.
  var vn = newSeq[uint32](n)
  for i in countdown(n - 1, 1):
    vn[i] = lo(uint64(b.d[i]) shl s or uint64(b.d[i - 1]) shr (32 - s))
  vn[0] = lo(uint64(b.d[0]) shl s)
  var un = newSeq[uint32](m + 1)
  un[m] = lo(uint64(x.d[m - 1]) shr (32 - s))
  for i in countdown(m - 1, 1):
    un[i] = lo(uint64(x.d[i]) shl s or uint64(x.d[i - 1]) shr (32 - s))
  un[0] = lo(uint64(x.d[0]) shl s)
  x.n = m - n + 1 # every quotient limb is written below
  let vtop = uint64(vn[n - 1])
  let vnext = uint64(vn[n - 2])
  for j in countdown(m - n, 0):
    # Estimate from the two top limbs, corrected by the next limb of the divisor.
    let top = uint64(un[j + n]) shl 32 or uint64(un[j + n - 1])
    var qhat = top div vtop
    var rhat = top mod vtop
    while (qhat shr 32) != 0 or qhat * vnext > (rhat shl 32 or uint64(un[j + n - 2])):
      qhat -= 1
      rhat += vtop
      if (rhat shr 32) != 0: break
    # un[j .. j + n] -= qhat * vn
    var carry, borrow = 0'u64
    for i in 0 ..< n:
      let p = qhat * uint64(vn[i]) + carry
      carry = p shr 32
      let t = uint64(un[i + j]) - (p and 0xFFFF_FFFF'u64) - borrow
      un[i + j] = lo(t)
      borrow = t shr 63
    let t = uint64(un[j + n]) - carry - borrow
    un[j + n] = lo(t)
    if (t shr 63) != 0:
      # qhat was one too large: add the divisor back.
      qhat -= 1
      carry = 0
      for i in 0 ..< n:
        let w = uint64(un[i + j]) + uint64(vn[i]) + carry
        un[i + j] = lo(w)
        carry = w shr 32
      un[j + n] = lo(uint64(un[j + n]) + carry)
    x.d[j] = lo(qhat)
  x.trim()

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 27
  var num = small(1)
  var acc = small(0)
  var den = small(1)
  var t = small(0)
  var d3 = small(0)
  var d4 = small(0)
  var k = 0'u32
  var i = 0
  while i < n:
    inc k
    let k2 = 2 * k + 1
    t.mulFrom(num, 2) # acc = (acc + 2 * num) * k2
    acc.addSigned(t, false)
    acc.mulSmall(k2)
    den.mulSmall(k2)
    num.mulSmall(k)
    if cmp(num, acc) > 0: continue
    d3.mulFrom(num, 3) # d3 = (3 * num + acc) / den, acc >= num > 0 here
    d3.addAbs(acc)
    d3.divide(den)
    d4.mulFrom(num, 4) # d4 = (4 * num + acc) / den
    d4.addAbs(acc)
    d4.divide(den)
    if cmp(d3, d4) != 0: continue
    let digit = if d3.n > 0: d3.d[0] else: 0'u32
    stdout.write(char(ord('0') + int(digit)))
    inc i
    if i mod 10 == 0: stdout.write("\t:", i, "\n")
    t.mulFrom(den, digit) # acc = (acc - d3 * den) * 10
    acc.addSigned(t, true)
    acc.mulSmall(10)
    num.mulSmall(10)
  if i mod 10 != 0:
    stdout.write(spaces(10 - i mod 10), "\t:", i, "\n")

main()
