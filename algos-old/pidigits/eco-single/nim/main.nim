# pidigits, single-threaded, table eco-single (see eco-single/README.md): the spigot of Gibbons
# (num, acc, den), one term per step and one digit test with two divisions, with the BigInt of the
# Nimble package bigints (nim-lang/bigints, in pure Nim): Nim has no multiprecision integers in its
# standard library.
# Non vérifié : écrit sans toolchain Nim.

import std/[options, os, strutils]
import bigints

let n = if paramCount() > 0: parseInt(paramStr(1)) else: 27
var
  num = initBigInt(1)
  acc = initBigInt(0)
  den = initBigInt(1)
let
  three = initBigInt(3)
  four = initBigInt(4)
  ten = initBigInt(10)
var line = newString(10)
var i = 0
var k = 0
var output = ""
while i < n:
  inc k
  let k2 = initBigInt(2 * k + 1)
  acc = (acc + num + num) * k2   # acc = (acc + 2 num) * k2
  den = den * k2
  num = num * initBigInt(k)
  if num > acc: continue
  let d3 = (three * num + acc) div den
  let d4 = (four * num + acc) div den
  if d3 != d4: continue
  let digit = get(toInt[int](d3))
  line[i mod 10] = char(ord('0') + digit)
  inc i
  if i mod 10 == 0: output.add(line & "\t:" & $i & "\n")
  acc = (acc - d3 * den) * ten
  num = num * ten
if i mod 10 != 0:
  for j in i mod 10 ..< 10: line[j] = ' '
  output.add(line & "\t:" & $i & "\n")
stdout.write(output)
