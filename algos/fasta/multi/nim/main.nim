# fasta, multi table (SPEC.md, annex A.4): the single program's algorithm, with the random
# sequences in blocks of B = 16384 lines of 60. For each block the main thread steps the one
# generator once per nucleotide, in order; then T threads (BENCH_CPU, std/typedthreads, created
# then joined for each block) each choose the nucleotides of a contiguous run of lines, L*t/T to
# L*(t+1)/T, by the single's linear search into the block buffer; then the main thread writes the
# block in one writeBuffer to the buffered stdout. The ALU repeat stays on the main thread, line by
# line. The threads reach the buffers through pointers to the seqs, so every access keeps its
# bounds check.

import std/[cpuinfo, os, strutils, syncio, typedthreads]

const
  IM = 139968'u32
  IA = 3877'u32
  IC = 29573'u32
  LINE = 60
  BlockLines = 16384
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

proc repeatFasta(header: string, count: int) =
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

proc threadCount(): int =
  try:
    result = parseInt(getEnv("BENCH_CPU"))
  except ValueError:
    result = 0
  if result <= 0:
    result = max(countProcessors(), 1)

# The lines first to last of a block of m draws r: their nucleotides at byte 61*l of output.
type Job = object
  r: ptr seq[float64]
  output: ptr seq[char]
  cumulative: ptr seq[float64]
  symbols: ptr string
  m, first, last: int

proc chooseLines(job: Job) {.thread.} =
  let k = job.symbols[].len
  for l in job.first ..< job.last:
    let start = l * LINE
    let n = min(job.m - start, LINE)
    let at = l * (LINE + 1)
    for i in 0 ..< n:
      let x = job.r[][start + i]
      var j = 0
      while j < k - 1 and x >= job.cumulative[][j]:
        inc j
      job.output[][at + i] = job.symbols[][j]
    job.output[][at + n] = '\n'

proc randomFasta(header, symbols: string, probabilities: openArray[float64], count, nt: int) =
  var cumulative = newSeq[float64](probabilities.len)
  var sum = 0.0
  for i, p in probabilities:
    sum += p
    cumulative[i] = sum
  stdout.write(header)
  var alphabet = symbols
  var r = newSeq[float64](BlockLines * LINE)
  var output = newSeq[char](BlockLines * (LINE + 1))
  var running = newSeq[Thread[Job]](nt)
  var left = count
  while left > 0:
    let m = min(left, BlockLines * LINE)
    let nl = (m + LINE - 1) div LINE
    for i in 0 ..< m:
      r[i] = randomNext()
    for t in 0 ..< nt:
      createThread(running[t], chooseLines, Job(r: addr r, output: addr output,
        cumulative: addr cumulative, symbols: addr alphabet, m: m,
        first: nl * t div nt, last: nl * (t + 1) div nt))
    joinThreads(running)
    discard stdout.writeBuffer(addr output[0], m + nl)
    left -= m

let n = if paramCount() > 0: parseInt(paramStr(1)) else: 1000
let nt = threadCount()
repeatFasta(">ONE Homo sapiens alu\n", n * 2)
randomFasta(">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY",
  [0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02], n * 3, nt)
randomFasta(">THREE Homo sapiens frequency\n", "acgt",
  [0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008], n * 5, nt)
stdout.flushFile()
