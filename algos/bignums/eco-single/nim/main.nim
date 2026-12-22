# bignums, eco-single (SPEC.md, annex A.1): four computations on the BigInt of the Nimble package
# bigints (Nim has no multiprecision integers in its standard library; stint is fixed-width), each
# converted to decimal text by the library ($): 6000! (f = f * k for k = 2..6000), fib(100000)
# ((a, b) = (b, a + b): a += b, then swap), sqrt(2) to 1000 decimals (s = 2 * 10^2000,
# x = 14 * 10^999, twelve Newton steps x = (x + s / x) / 2) and e to 1000 decimals (term = 10^1010,
# e = term, then term = term / k and e = e + term for k = 1..459, and e = e / 10^10); the numbers
# are positive, so the floored div of bigints is the truncated division. bigints has no operation
# with a machine integer: a small factor or divisor is a BigInt too. The four run r times on one
# thread; the lines of the last round are printed, then the total length of the 4r decimal texts.

import std/[os, strutils]
import bigints

proc decimals(name, t: string): string =
  name & ": " & t[0] & "." & t[1 .. 10] & " ... " & t[^20 .. ^1]

# Each computation returns its line and the length of its decimal text.

proc factorial(): (string, int) =
  var f = initBigInt(1)
  for k in 2 .. 6000: f *= initBigInt(k)
  let t = $f
  var sum = 0
  for c in t: sum += ord(c) - ord('0')
  ("6000!: " & $t.len & " digits, sum " & $sum, t.len)

proc fibonacci(): (string, int) =
  var a = initBigInt(0)
  var b = initBigInt(1)
  for _ in 1 .. 100_000: # (a, b) = (b, a + b)
    a += b
    swap(a, b)
  let t = $a
  ("fib(100000): " & $t.len & " digits, last " & t[^20 .. ^1], t.len)

proc sqrt2(): (string, int) =
  let s = pow(initBigInt(10), 2000) * initBigInt(2)
  var x = pow(initBigInt(10), 999) * initBigInt(14)
  let two = initBigInt(2)
  for _ in 1 .. 12: x = (x + s div x) div two
  let t = $x
  (decimals("sqrt(2)", t), t.len)

proc euler(): (string, int) =
  var term = pow(initBigInt(10), 1010)
  var e = term
  for k in 1 .. 459:
    term = term div initBigInt(k)
    e += term
  e = e div pow(initBigInt(10), 10)
  let t = $e
  (decimals("e", t), t.len)

proc main() =
  let r = if paramCount() > 0: parseInt(paramStr(1)) else: 1
  var last: array[4, (string, int)]
  var digits = 0
  for _ in 1 .. r:
    last = [factorial(), fibonacci(), sqrt2(), euler()]
    for computation in last: digits += computation[1]
  var output = ""
  for computation in last: output.add(computation[0] & "\n")
  output.add("digits: " & $digits & "\n")
  stdout.write(output)

main()
