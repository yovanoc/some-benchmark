# bignums, opt (SPEC.md, §5.4 and annex A.1): the single program, plus family 1 (standard threads,
# free split). The rounds run one after the other; inside a round, its four independent
# computations are taken one by one, longest first, from an atomic counter by min(BENCH_CPU, 4)
# threads (std/typedthreads, the main thread included), each with its own integers.
# The computations, on multiprecision naturals, each converted to decimal text: 6000! (f = f * k for
# k = 2..6000), fib(100000) (a = a + b, then a and b swapped), sqrt(2) to 1000 decimals
# (s = 2 * 10^2000, x = 14 * 10^999, twelve Newton steps x = (x + s / x) / 2) and e to 1000
# decimals (term = 10^1010, e = term, then term = term / k and e = e + term for k = 1..459, and
# e = e / 10^10). The four run r times; the lines of the last round are printed, then the total
# length of the 4r decimal texts.
# The arithmetic is written here: 32-bit limbs in base 2^32, least significant first, no leading
# zero limb, in a seq; 64-bit intermediate products and carries; one-pass addition, and
# multiplication and division by a one-limb number; Knuth's algorithm D for the long division;
# decimal text by repeated division of a copy by 10^9.

import std/[atomics, bitops, cpuinfo, os, strutils, typedthreads]

type Big = object
  ## A natural number: limbs least significant first, no leading zero limb, empty for zero.
  d: seq[uint32]

template lo(x: uint64): uint32 = uint32(x and 0xFFFF_FFFF'u64)

proc trim(x: var Big) =
  var n = x.d.len
  while n > 0 and x.d[n - 1] == 0: dec n
  x.d.setLen(n)

proc small(v: uint32): Big =
  result.d = @[v]
  result.trim()

proc add(x: var Big, y: Big) =
  ## x = x + y: one pass, carry propagated.
  let n = y.d.len
  if x.d.len < n: x.d.setLen(n) # the new limbs are zero
  var carry = 0'u64
  for i in 0 ..< n:
    let s = uint64(x.d[i]) + uint64(y.d[i]) + carry
    x.d[i] = lo(s)
    carry = s shr 32
  for i in n ..< x.d.len:
    let s = uint64(x.d[i]) + carry
    x.d[i] = lo(s)
    carry = s shr 32
  if carry != 0: x.d.add(lo(carry))

proc mulSmall(x: var Big, m: uint32) =
  ## x = x * m: one pass, 64-bit carry.
  var carry = 0'u64
  for i in 0 ..< x.d.len:
    let p = uint64(x.d[i]) * uint64(m) + carry
    x.d[i] = lo(p)
    carry = p shr 32
  if carry != 0: x.d.add(lo(carry))
  x.trim() # m = 0

proc divSmall(x: var Big, m: uint32): uint32 =
  ## x = x div m, returns x mod m: one pass from the most significant limb.
  var rem = 0'u64
  for i in countdown(x.d.len - 1, 0):
    let cur = rem shl 32 or uint64(x.d[i])
    x.d[i] = lo(cur div uint64(m))
    rem = cur mod uint64(m)
  x.trim()
  lo(rem)

proc cmp(a, b: Big): int =
  ## Number of limbs, then limbs from the most significant.
  if a.d.len != b.d.len: return (if a.d.len < b.d.len: -1 else: 1)
  for i in countdown(a.d.len - 1, 0):
    if a.d[i] != b.d[i]: return (if a.d[i] < b.d[i]: -1 else: 1)
  0

proc divide(a, b: Big): Big =
  ## a div b, truncated: Knuth's algorithm D (TAOCP vol. 2, 4.3.1) in base 2^32, on copies of a and
  ## b shifted left until the top bit of b is set; a one-limb divisor goes through divSmall.
  if b.d.len == 1:
    result = a
    discard result.divSmall(b.d[0])
    return
  if cmp(a, b) < 0: return
  let m = a.d.len
  let n = b.d.len
  let s = countLeadingZeroBits(b.d[n - 1])
  # The 64-bit shift gives 0 where a 32-bit shift by 32 (s = 0) would overflow.
  var vn = newSeq[uint32](n)
  for i in countdown(n - 1, 1):
    vn[i] = b.d[i] shl s or lo(uint64(b.d[i - 1]) shr (32 - s))
  vn[0] = b.d[0] shl s
  var un = newSeq[uint32](m + 1)
  un[m] = lo(uint64(a.d[m - 1]) shr (32 - s))
  for i in countdown(m - 1, 1):
    un[i] = a.d[i] shl s or lo(uint64(a.d[i - 1]) shr (32 - s))
  un[0] = a.d[0] shl s
  result.d = newSeq[uint32](m - n + 1)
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
    # un[j .. j+n] -= qhat * vn
    var carry = 0'u64
    var borrow = 0'u64
    for i in 0 ..< n:
      let p = qhat * uint64(vn[i]) + carry
      carry = p shr 32
      let t = uint64(un[j + i]) - (p and 0xFFFF_FFFF'u64) - borrow
      un[j + i] = lo(t)
      borrow = t shr 63
    let t = uint64(un[j + n]) - carry - borrow
    un[j + n] = lo(t)
    if (t shr 63) != 0:
      # qhat was one too large: add the divisor back.
      qhat -= 1
      carry = 0
      for i in 0 ..< n:
        let sum = uint64(un[j + i]) + uint64(vn[i]) + carry
        un[j + i] = lo(sum)
        carry = sum shr 32
      un[j + n] = lo(uint64(un[j + n]) + carry)
    result.d[j] = lo(qhat)
  result.trim()

proc text(x: Big): string =
  ## Decimal text: repeated division of a copy by 10^9, the chunks written from the last one, on 9
  ## digits padded with zeros except the first.
  var t = x
  # 9.64 digits per limb: at most n * 10 / 9 + 2 chunks of 9 digits.
  var chunks = newSeqOfCap[uint32](x.d.len * 10 div 9 + 2)
  while t.d.len > 0: chunks.add(t.divSmall(1_000_000_000))
  result = newStringOfCap(9 * chunks.len + 1)
  let first = if chunks.len > 0: chunks.pop() else: 0'u32
  result.add(intToStr(int(first)))
  for k in countdown(chunks.len - 1, 0): result.add(intToStr(int(chunks[k]), 9))

proc power10(n: int): Big =
  ## 10^n: 1 multiplied n times by 10.
  result = small(1)
  for _ in 1 .. n: result.mulSmall(10)

proc decimals(name, t: string): string =
  name & ": " & t[0] & "." & t[1 .. 10] & " ... " & t[^20 .. ^1]

# Each computation returns its line and the length of its decimal text.

proc factorial(): (string, int) =
  var f = small(1)
  for k in 2 .. 6000: f.mulSmall(uint32(k))
  let t = text(f)
  var sum = 0
  for c in t: sum += ord(c) - ord('0')
  ("6000!: " & $t.len & " digits, sum " & $sum, t.len)

proc fibonacci(): (string, int) =
  var a = small(0)
  var b = small(1)
  for _ in 1 .. 100_000:
    a.add(b)
    swap(a, b) # the two seqs, without copying them
  let t = text(a)
  ("fib(100000): " & $t.len & " digits, last " & t[^20 .. ^1], t.len)

proc sqrt2(): (string, int) =
  var s = power10(2000)
  s.mulSmall(2)
  var x = power10(999)
  x.mulSmall(14)
  for _ in 1 .. 12:
    let q = divide(s, x)
    x.add(q)
    discard x.divSmall(2)
  let t = text(x)
  (decimals("sqrt(2)", t), t.len)

proc euler(): (string, int) =
  var term = power10(1010)
  var e = term
  for k in 1 .. 459:
    discard term.divSmall(uint32(k))
    e.add(term)
  e = divide(e, power10(10))
  let t = text(e)
  (decimals("e", t), t.len)

type Round = object
  ## A round: the index of the next computation to take, then the line and the text length of each.
  next: Atomic[int]
  lines: array[4, (string, int)]

proc work(round: ptr Round) {.thread.} =
  ## Takes the computations of the round one by one, longest first, until none is left.
  while true:
    case round.next.fetchAdd(1, moRelaxed)
    of 0: round.lines[1] = fibonacci()
    of 1: round.lines[0] = factorial()
    of 2: round.lines[2] = sqrt2()
    of 3: round.lines[3] = euler()
    else: break

proc threads(): int =
  ## BENCH_CPU when it holds a positive number, else the number of processors.
  try:
    result = parseInt(getEnv("BENCH_CPU"))
  except ValueError:
    result = 0
  if result <= 0: result = countProcessors()
  if result <= 0: result = 1

proc main() =
  let r = if paramCount() > 0: parseInt(paramStr(1)) else: 1
  let spawned = min(threads(), 4) - 1
  var helpers: array[3, Thread[ptr Round]] # a Thread is reusable once joined
  var round: Round
  var digits = 0
  for _ in 1 .. r:
    round.next.store(0, moRelaxed)
    for i in 0 ..< spawned: createThread(helpers[i], work, addr round)
    work(addr round)
    for i in 0 ..< spawned: joinThread(helpers[i])
    for computation in round.lines: digits += computation[1]
  var output = ""
  for computation in round.lines: output.add(computation[0] & "\n")
  output.add("digits: " & $digits & "\n")
  stdout.write(output)

main()
