# fasta, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table, the
# single-thread algorithm by blocks of 1024 lines; for each block the main thread steps the linear
# congruential generator once per nucleotide, BENCH_CPU threads (contiguous runs of lines, created
# then joined for every block) choose the nucleotides by the linear search of the single program,
# then the main thread writes the block. A lookup table indexed by the generator state would
# replace the linear search, i.e. change the work (see the criterion in SPEC.md, section 5.4): the
# program is the one of the multi-thread table.

import std/[cpuinfo, os, strutils, typedthreads]

const
  IM = 139968'u32
  IA = 3877'u32
  IC = 29573'u32
  LINE = 60
  BlockLines = 1024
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

type Job = object
  r: ptr UncheckedArray[float64]
  output: ptr UncheckedArray[char]
  cumulative: ptr UncheckedArray[float64]
  symbols: cstring
  k, m, first, last: int

proc lines(job: Job) {.thread.} =
  for l in job.first ..< job.last:
    let start = l * LINE
    let n = min(job.m - start, LINE)
    let at = l * (LINE + 1)
    for i in 0 ..< n:
      let x = job.r[start + i]
      var j = 0
      while j < job.k - 1 and x >= job.cumulative[j]:
        inc j
      job.output[at + i] = job.symbols[j]
    job.output[at + n] = '\n'

proc threads(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = countProcessors()

proc random(header: string, symbols: string, probabilities: openArray[float64], count: int) =
  var cumulative = newSeq[float64](probabilities.len)
  var sum = 0.0
  for i, p in probabilities:
    sum += p
    cumulative[i] = sum
  stdout.write(header)
  let nt = threads()
  var r = newSeq[float64](BlockLines * LINE)
  var output = newSeq[char](BlockLines * (LINE + 1))
  var running = newSeq[Thread[Job]](nt)
  var left = count
  while left > 0:
    let m = min(left, BlockLines * LINE)
    let nl = (m + LINE - 1) div LINE
    for i in 0 ..< m: r[i] = randomNext()
    for t in 0 ..< nt:
      createThread(running[t], lines, Job(r: cast[ptr UncheckedArray[float64]](addr r[0]),
        output: cast[ptr UncheckedArray[char]](addr output[0]),
        cumulative: cast[ptr UncheckedArray[float64]](addr cumulative[0]), symbols: cstring(symbols),
        k: symbols.len, m: m, first: nl * t div nt, last: nl * (t + 1) div nt))
    joinThreads(running)
    discard stdout.writeBuffer(addr output[0], m + nl)
    left -= m

let n = if paramCount() > 0: parseInt(paramStr(1)) else: 1000
repeat(">ONE Homo sapiens alu\n", n * 2)
random(">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY",
  [0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02], n * 3)
random(">THREE Homo sapiens frequency\n", "acgt",
  [0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008], n * 5)
stdout.flushFile()
