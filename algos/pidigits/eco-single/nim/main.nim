# pidigits, eco-single (SPEC.md, annex A.10): Gibbons' spigot on the BigInt of the Nimble package
# bigints (nim-lang/bigints, in pure Nim; Nim has no multiprecision integers in its standard
# library), which has no multiplication by a machine integer: each small factor is multiplied as a
# BigInt built from it. For each term k: acc = (acc + 2 * num) * (2k + 1), den = den * (2k + 1),
# num = num * k; when num <= acc, d3 = (3 * num + acc) div den and d4 = (4 * num + acc) div den
# (bigints' div is floored, the same as truncated on these positive numbers); when they agree, d3
# is the next digit, printed (10 a line, then a tab and the count) and taken out:
# acc = (acc - d3 * den) * 10, num = num * 10.
# Not verified: written without the Nim toolchain.

import std/[os, strutils]
import bigints

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 27
  let two = initBigInt(2)
  let three = initBigInt(3)
  let four = initBigInt(4)
  let ten = initBigInt(10)
  var num = initBigInt(1)
  var acc = initBigInt(0)
  var den = initBigInt(1)
  var k = 0
  var i = 0
  while i < n:
    inc k
    let k2 = initBigInt(2 * k + 1)
    acc = (acc + num * two) * k2
    den = den * k2
    num = num * initBigInt(k)
    if num > acc: continue
    let d3 = (num * three + acc) div den
    let d4 = (num * four + acc) div den
    if d3 != d4: continue
    stdout.write($d3)
    inc i
    if i mod 10 == 0: stdout.write("\t:", i, "\n")
    acc = (acc - d3 * den) * ten
    num = num * ten
  if i mod 10 != 0:
    stdout.write(spaces(10 - i mod 10), "\t:", i, "\n")

main()
