# fasta, single-threaded, the plain algorithm of the single-thread table (see single/README.md): one
# linear congruential generator stepped once per nucleotide, the nucleotide chosen by a linear
# search in the cumulative probabilities, the lines of 60 written one by one to stdout (a File,
# buffered by the C library).

import std/[os, strutils]

const
  IM = 139968'u32
  IA = 3877'u32
  IC = 29573'u32
  LINE = 60
  ALU = "GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGG" &
    "GAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGA" &
    "CCAGCCTGGCCAACATGGTGAAACCCCGTCTCTACTAAAAAT" &
    "ACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCA" &
    "GCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAACCCGGG" &
    "AGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCC" &
    "AGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA"

var seed = 42'u32

proc randomNext(): float64 =
  seed = (seed * IA + IC) mod IM
  float64(seed) / float64(IM)

proc repeat(header: string, count: int) =
  stdout.write(header)
  var line: array[LINE + 1, char]
  var pos = 0
  var left = count
  while left > 0:
    let n = min(left, LINE)
    for i in 0 ..< n:
      line[i] = ALU[pos]
      pos = if pos + 1 == ALU.len: 0 else: pos + 1
    line[n] = '\n'
    discard stdout.writeBuffer(addr line[0], n + 1)
    left -= n

proc random(header: string, symbols: string, probabilities: openArray[float64], count: int) =
  var cumulative = newSeq[float64](probabilities.len)
  var sum = 0.0
  for i, p in probabilities:
    sum += p
    cumulative[i] = sum
  stdout.write(header)
  let k = symbols.len
  var line: array[LINE + 1, char]
  var left = count
  while left > 0:
    let n = min(left, LINE)
    for i in 0 ..< n:
      let r = randomNext()
      var j = 0
      while j < k - 1 and r >= cumulative[j]:
        inc j
      line[i] = symbols[j]
    line[n] = '\n'
    discard stdout.writeBuffer(addr line[0], n + 1)
    left -= n

let n = if paramCount() > 0: parseInt(paramStr(1)) else: 1000
repeat(">ONE Homo sapiens alu\n", n * 2)
random(">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY",
  [0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02], n * 3)
random(">THREE Homo sapiens frequency\n", "acgt",
  [0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008], n * 5)
stdout.flushFile()
