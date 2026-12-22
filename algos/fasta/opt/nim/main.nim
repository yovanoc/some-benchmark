# fasta, opt table (SPEC.md §5.4, annex A.4): the single program's algorithm and output (one
# generator stepped once per nucleotide in output order, a linear search in the cumulative
# probabilities), with standard threads in a free split (family 1). The random sequences go by
# blocks of 16384 lines of 60, in a pipeline whose three stages run at once: one thread draws block
# k+1, the main thread writes block k-1 in one writeBuffer to the buffered stdout, and every thread
# that is free chooses the nucleotides of block k, taking the next run of 256 lines from an atomic
# counter. The generator, sequential, sets the pace; in the multi program the search and the write
# wait for it, here they run beside it. At most BENCH_CPU threads (std/typedthreads), created then
# joined for each block; with one, the stages run in turn on the main thread. The ALU repeat stays
# on the main thread, line by line. The threads reach the buffers through pointers to the seqs, so
# every access keeps its bounds check.

import std/[atomics, cpuinfo, os, strutils, syncio, typedthreads]

const
  IM = 139968'u32
  IA = 3877'u32
  IC = 29573'u32
  LINE = 60
  BlockSize = 16384 * LINE
  RunLines = 256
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

proc draw(r: var seq[float64], count: int) =
  for i in 0 ..< count:
    r[i] = randomNext()

# Block k: its m draws r and its text of L lines of 61 bytes, cut into runs of RunLines lines that
# the threads take one by one; rNext and nextCount: where the drawing thread puts block k+1.
type Job = object
  r, rNext: ptr seq[float64]
  text: ptr seq[char]
  cumulative: ptr seq[float64]
  symbols: ptr string
  m, lineCount, runs, nextCount: int
  taken: ptr Atomic[int]

proc searchRuns(job: Job) {.thread.} =
  let k = job.symbols[].len
  while true:
    let run = job.taken[].fetchAdd(1, moRelaxed)
    if run >= job.runs:
      break
    for l in run * RunLines ..< min((run + 1) * RunLines, job.lineCount):
      let start = l * LINE
      let n = min(job.m - start, LINE)
      let at = l * (LINE + 1)
      for i in 0 ..< n:
        let x = job.r[][start + i]
        var j = 0
        while j < k - 1 and x >= job.cumulative[][j]:
          inc j
        job.text[][at + i] = job.symbols[][j]
      job.text[][at + n] = '\n'

proc drawThenSearch(job: Job) {.thread.} =
  draw(job.rNext[], job.nextCount)
  searchRuns(job)

proc randomFasta(header, symbols: string, probabilities: openArray[float64], count, nt: int) =
  var cumulative = newSeq[float64](probabilities.len)
  var sum = 0.0
  for i, p in probabilities:
    sum += p
    cumulative[i] = sum
  stdout.write(header)
  var alphabet = symbols
  let size = min(count, BlockSize)
  var r = newSeq[float64](size)
  var rNext = newSeq[float64](size)
  var text = newSeq[char](size + (size + LINE - 1) div LINE)
  var textPrev = newSeq[char](text.len)
  var running = newSeq[Thread[Job]](nt - 1)
  var taken: Atomic[int]
  var prev = 0
  draw(r, size)
  var start = 0
  while start < count:
    let m = min(count - start, BlockSize)
    let nl = (m + LINE - 1) div LINE
    taken.store(0, moRelaxed)
    let job = Job(r: addr r, rNext: addr rNext, text: addr text, cumulative: addr cumulative,
      symbols: addr alphabet, m: m, lineCount: nl, runs: (nl + RunLines - 1) div RunLines,
      nextCount: min(count - start - m, BlockSize), taken: addr taken)
    if nt > 1:
      createThread(running[0], drawThenSearch, job)
      for t in 1 ..< nt - 1:
        createThread(running[t], searchRuns, job)
    else:
      draw(rNext, job.nextCount)
    if prev > 0:
      discard stdout.writeBuffer(addr textPrev[0], prev)
    searchRuns(job)
    joinThreads(running)
    swap(r, rNext)
    swap(text, textPrev)
    prev = m + nl
    start += m
  if prev > 0:
    discard stdout.writeBuffer(addr textPrev[0], prev)

let n = if paramCount() > 0: parseInt(paramStr(1)) else: 1000
let nt = threadCount()
repeatFasta(">ONE Homo sapiens alu\n", n * 2)
randomFasta(">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY",
  [0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02], n * 3, nt)
randomFasta(">THREE Homo sapiens frequency\n", "acgt",
  [0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008], n * 5, nt)
stdout.flushFile()
