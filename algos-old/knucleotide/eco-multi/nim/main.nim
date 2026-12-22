# k-nucleotide, multithreaded, the plain algorithm of the multi-thread table (see
# multi/README.md): the single-thread algorithm, whose count of each length k is split into
# BENCH_CPU contiguous runs of positions, one thread per run (created then joined for every k),
# each counting into its own hash table; the main thread then adds the tables together.
# (std/tables Table[uint64, int]).

import std/[algorithm, cpuinfo, os, strutils, tables, typedthreads]

proc code(c: char): uint64 =
  case c
  of 'A': 0
  of 'C': 1
  of 'G': 2
  else: 3

proc count(seq: ptr UncheckedArray[char], k, first, last: int, table: var Table[uint64, int]) =
  for i in first ..< last:
    var key = 0'u64
    for j in 0 ..< k:
      key = key * 4 + code(seq[i + j])
    table.mgetOrPut(key, 0) += 1

type Job = object
  seq: ptr UncheckedArray[char]
  k, first, last: int
  table: ptr Table[uint64, int]

proc run(job: Job) {.thread.} =
  count(job.seq, job.k, job.first, job.last, job.table[])

proc threads(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = countProcessors()

proc tableOf(seq: string, k: int): Table[uint64, int] =
  let positions = max(seq.len - k + 1, 0)
  let nt = threads()
  var tables = newSeq[Table[uint64, int]](nt)
  var running = newSeq[Thread[Job]](nt)
  for t in 0 ..< nt:
    tables[t] = initTable[uint64, int]()
    createThread(running[t], run, Job(seq: cast[ptr UncheckedArray[char]](unsafeAddr seq[0]), k: k,
      first: positions * t div nt, last: positions * (t + 1) div nt, table: addr tables[t]))
  joinThreads(running)
  result = move tables[0]
  for t in 1 ..< nt:
    for key, n in tables[t]:
      result.mgetOrPut(key, 0) += n

proc frequencies(output: var string, seq: string, k: int) =
  var entries: seq[(uint64, int)]
  for key, n in tableOf(seq, k): entries.add((key, n))
  entries.sort(proc (a, b: (uint64, int)): int =
    if a[1] != b[1]: cmp(b[1], a[1]) else: cmp(a[0], b[0]))
  let total = float64(seq.len - k + 1)
  for (key, n) in entries:
    var text = newString(k)
    for j in 0 ..< k: text[j] = "ACGT"[int((key shr (2 * (k - 1 - j))) and 3)]
    output.add(text & " " & formatFloat(100.0 * float64(n) / total, ffDecimal, 3) & "\n")
  output.add("\n")

proc occurrences(output: var string, seq: string, motif: string) =
  let table = tableOf(seq, motif.len)
  var key = 0'u64
  for c in motif: key = key * 4 + code(c)
  output.add($table.getOrDefault(key, 0) & "\t" & motif & "\n")

let input = stdin.readAll()
var sequence = newStringOfCap(input.len)
var inside = false
for line in input.split('\n'):
  if line.len > 0 and line[0] == '>':
    if inside: break
    inside = line.startsWith(">THREE")
  elif inside:
    sequence.add(line.toUpperAscii())
var output = ""
frequencies(output, sequence, 1)
frequencies(output, sequence, 2)
for motif in ["GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"]:
  occurrences(output, sequence, motif)
stdout.write(output)
