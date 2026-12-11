# pidigits, Nim version: step-by-step spigot algorithm, single-threaded as the
# task requires.
#
# Adapted from bench/algorithm/pidigits/1.nim of Programming-Language-Benchmarks
# (MIT License), by hanabi1224 and contributors:
# https://github.com/hanabi1224/Programming-Language-Benchmarks/blob/main/bench/algorithm/pidigits/1.nim
#
# Changes: the nimble package "bigints" is replaced by GMP through FFI (as in
# the C #2 Benchmarks Game program), with in-place operations on a fixed set of
# integers; the small factors (k and constants) are native integers.

import std/[os, strutils]

const H = "<gmp.h>"

type Mpz {.importc: "__mpz_struct", header: H.} = object

{.push header: H.}
proc init(x: ptr Mpz) {.importc: "mpz_init".}
proc initSet(x: ptr Mpz, value: clong) {.importc: "mpz_init_set_si".}
proc tdivQ(q, n, d: ptr Mpz) {.importc: "mpz_tdiv_q".}
proc cmp(a, b: ptr Mpz): cint {.importc: "mpz_cmp".}
proc getSi(x: ptr Mpz): clong {.importc: "mpz_get_si".}
proc mulSi(r, a: ptr Mpz, b: clong) {.importc: "mpz_mul_si".}
proc mul(r, a, b: ptr Mpz) {.importc: "mpz_mul".}
proc add(r, a, b: ptr Mpz) {.importc: "mpz_add".}
proc sub(r, a, b: ptr Mpz) {.importc: "mpz_sub".}
{.pop.}

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 27
  if n <= 0: return
  var numbers: array[6, Mpz]
  let
    n1 = addr numbers[0]
    n2 = addr numbers[1]
    d = addr numbers[2]
    u = addr numbers[3]
    v = addr numbers[4]
    w = addr numbers[5]
  initSet(n1, 4)
  initSet(n2, 3)
  initSet(d, 1)
  init(u)
  init(v)
  init(w)

  var
    digitsPrinted = 0
    k = 1
  while true:
    tdivQ(u, n1, d)
    tdivQ(v, n2, d)
    if cmp(u, v) == 0:
      stdout.write(char(ord('0') + int(getSi(u))))
      inc digitsPrinted
      let modTen = digitsPrinted mod 10
      if modTen == 0:
        stdout.write("\t:", $digitsPrinted, "\n")
      if digitsPrinted >= n:
        if modTen > 0:
          stdout.write(spaces(10 - modTen), "\t:", $digitsPrinted, "\n")
        break
      # n1 = 10 n1 - 10 u d, n2 = 10 n2 - 10 u d
      mulSi(u, u, 10)
      mul(u, u, d)
      mulSi(n1, n1, 10)
      sub(n1, n1, u)
      mulSi(n2, n2, 10)
      sub(n2, n2, u)
    else:
      let k2 = k * 2
      mulSi(u, n1, clong(k2 - 1))
      add(v, n2, n2)
      mulSi(w, n1, clong(k - 1))
      add(n1, u, v)
      mulSi(u, n2, clong(k + 2))
      add(n2, w, u)
      mulSi(d, d, clong(k2 + 1))
      inc k

main()
