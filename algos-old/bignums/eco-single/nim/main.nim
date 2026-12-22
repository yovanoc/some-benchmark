# bignums, single-threaded, table eco-single (see eco-single/README.md): 6000!, fib(100000),
# sqrt(2) and e to 1000 decimals on multiprecision integers (Newton and a fixed-point series),
# each converted to decimal text, the whole repeated r times, with the BigInt of the Nimble package
# bigints (nim-lang/bigints, in pure Nim): Nim has no multiprecision integers in its standard library.
# Non vérifié : écrit sans toolchain Nim.

import std/[os, strutils]
import bigints

proc decimals(name, t: string): string =
  name & ": " & t[0] & "." & t[1 .. 10] & " ... " & t[^20 .. ^1]

proc factorial(): string =
  var f = initBigInt(1)
  for k in 2 .. 6000: f *= initBigInt(k)
  let t = $f
  var sum = 0
  for c in t: sum += ord(c) - ord('0')
  "6000!: " & $t.len & " digits, sum " & $sum

proc fibonacci(): string =
  var a = initBigInt(0)
  var b = initBigInt(1)
  for k in 0 ..< 100000:
    let c = a + b
    a = b
    b = c
  let t = $a
  "fib(100000): " & $t.len & " digits, last " & t[^20 .. ^1]

proc sqrt2(): string =
  let ten = initBigInt(10)
  let two = initBigInt(2)
  let s = two * pow(ten, 2000)
  var x = initBigInt(14) * pow(ten, 999)
  for k in 0 ..< 12:
    x = (x + s div x) div two
  decimals("sqrt(2)", $x)

proc euler(): string =
  let ten = initBigInt(10)
  var term = pow(ten, 1010)
  var e = term
  for k in 1 ..< 460:
    term = term div initBigInt(k)
    e += term
  decimals("e", $(e div pow(ten, 10)))

let r = if paramCount() > 0: parseInt(paramStr(1)) else: 1
var lines: seq[string]
for i in 0 ..< r:
  lines = @[factorial(), fibonacci(), sqrt2(), euler()]
stdout.write(lines.join("\n") & "\n")
