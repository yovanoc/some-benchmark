# bignums, optimized table (see SPEC.md, section 5.4): the single-thread algorithm, with the 4r computations
# (four per round, every round independent) taken one by one from an atomic counter by BENCH_CPU
# threads (std/typedthreads); the lines of the last round are printed. As in the single-thread table
# (see single/README.md): 6000!, fib(100000), sqrt(2) and e to 1000 decimals on multiprecision
# integers (Newton and a fixed-point series), each converted to decimal text, the whole repeated r
# times, with the multiprecision arithmetic written here: magnitudes in 32-bit limbs (base 2^32,
# least significant first) in a growable array, 64-bit intermediate products, schoolbook operations,
# Knuth's algorithm D for the long division, decimal text by repeated division by 10^9.
# Not verified: written without the Nim toolchain (nim is not installed here).

import std/[atomics, bitops, cpuinfo, os, strutils, typedthreads]

type Big = object
  ## A natural number: d least significant limb first, no leading zero limb, empty for zero.
  d: seq[uint32]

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

proc text(x: Big): string =
  ## Decimal text of x, by repeated division of a copy by 10^9.
  var t = x
  var chunks: seq[uint32]
  while t.d.len > 0: chunks.add(t.divSmall(1_000_000_000))
  if chunks.len == 0: return "0"
  result = $chunks[^1]
  for k in countdown(chunks.len - 2, 0): result.add(intToStr(int(chunks[k]), 9))

proc power10(e: int): Big =
  result = small(1)
  for _ in 0 ..< e: result.mulSmall(10)

proc decimals(name, t: string): string =
  name & ": " & t[0] & "." & t[1 .. 10] & " ... " & t[^20 .. ^1]

proc factorial(): string =
  var f = small(1)
  for k in 2'u32 .. 6000'u32: f.mulSmall(k)
  let t = text(f)
  var sum = 0
  for c in t: sum += ord(c) - ord('0')
  "6000!: " & $t.len & " digits, sum " & $sum

proc fibonacci(): string =
  var a = small(0)
  var b = small(1)
  for _ in 0 ..< 100000: # (a, b) = (b, a + b)
    a.add(b)
    swap(a, b)
  let t = text(a)
  "fib(100000): " & $t.len & " digits, last " & t[^20 .. ^1]

proc sqrt2(): string =
  var s = power10(2000) # s = 2 * 10^2000
  s.mulSmall(2)
  var x = power10(999) # x = 14 * 10^999 (1.4)
  x.mulSmall(14)
  for _ in 0 ..< 12: # x = (x + s / x) / 2
    let q = divide(s, x)
    x.add(q)
    x.divSmall(2)
  decimals("sqrt(2)", text(x))

proc euler(): string =
  let one = power10(1010) # fixed point: 1010 decimals
  var term = one
  var e = one
  for k in 1'u32 ..< 460'u32: # term = term / k ; e = e + term
    term.divSmall(k)
    e.add(term)
  e = divide(e, power10(10)) # keep 1000 decimals
  decimals("e", text(e))

type Worker = object
  tasks: int
  next: ptr Atomic[int]
  lines: ptr UncheckedArray[string]

proc work(w: Worker) {.thread.} =
  ## Takes computations from the shared counter until none is left.
  while true:
    let j = w.next[].fetchAdd(1, moRelaxed)
    if j >= w.tasks: break
    w.lines[j] = case j mod 4
      of 0: factorial()
      of 1: fibonacci()
      of 2: sqrt2()
      else: euler()

proc threads(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = countProcessors()

proc main() =
  let r = max(1, if paramCount() > 0: parseInt(paramStr(1)) else: 1)
  let tasks = 4 * r
  var lines = newSeq[string](tasks)
  var next: Atomic[int]
  next.store(0)
  var running = newSeq[Thread[Worker]](threads())
  for t in 0 ..< running.len:
    createThread(running[t], work, Worker(tasks: tasks, next: addr next,
      lines: cast[ptr UncheckedArray[string]](addr lines[0])))
  joinThreads(running)
  var output = ""
  for l in lines[tasks - 4 ..< tasks]: output.add(l & "\n")
  stdout.write(output)

main()
