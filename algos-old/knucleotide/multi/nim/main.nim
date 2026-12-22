# k-nucleotide, multithreaded, the plain algorithm of the multi-thread table (see
# multi/README.md): the single-thread algorithm, whose count of each length k is split into
# BENCH_CPU contiguous runs of positions, one thread per run (created then joined for every k),
# each counting into its own hash table; the main thread then adds the tables together.
# The hash table is the one single/README.md imposes, written here: open addressing, uint64 keys
# and uint32 counts in two seqs, power-of-two capacity (1024 at first), multiplicative hash, linear
# probing, doubled when more than half full.
# Non vérifié : écrit sans toolchain Nim.

import std/[algorithm, cpuinfo, os, strutils, typedthreads]

type Table = object
  ## The hash table single/README.md imposes. A slot is empty when its count is 0: every key held
  ## has been counted at least once.
  keys: seq[uint64]
  counts: seq[uint32]
  bits, size: int

proc initTable(bits: int): Table =
  Table(keys: newSeq[uint64](1 shl bits), counts: newSeq[uint32](1 shl bits), bits: bits)

proc slot(t: Table, key: uint64): int =
  int((key * 0x9E3779B97F4A7C15'u64) shr (64 - t.bits))

proc add(t: var Table, key: uint64, n: uint32) =
  let mask = t.counts.len - 1
  var i = t.slot(key)
  while t.counts[i] != 0:
    if t.keys[i] == key:
      t.counts[i] += n
      return
    i = (i + 1) and mask
  t.keys[i] = key
  t.counts[i] = n
  inc t.size
  if t.size * 2 > mask + 1:   # more than half full: double, reinsert every entry
    let old = move t
    t = initTable(old.bits + 1)
    for j in 0 ..< old.counts.len:
      if old.counts[j] != 0: t.add(old.keys[j], old.counts[j])

proc get(t: Table, key: uint64): uint32 =
  let mask = t.counts.len - 1
  var i = t.slot(key)
  while t.counts[i] != 0:
    if t.keys[i] == key: return t.counts[i]
    i = (i + 1) and mask

proc addAll(t: var Table, other: Table) =
  for j in 0 ..< other.counts.len:
    if other.counts[j] != 0: t.add(other.keys[j], other.counts[j])

proc code(c: char): uint64 =
  case c
  of 'A': 0
  of 'C': 1
  of 'G': 2
  else: 3

proc count(seq: ptr UncheckedArray[char], k, first, last: int, table: var Table) =
  for i in first ..< last:
    var key = 0'u64
    for j in 0 ..< k:
      key = key * 4 + code(seq[i + j])
    table.add(key, 1)

type Job = object
  seq: ptr UncheckedArray[char]
  k, first, last: int
  table: ptr Table

proc run(job: Job) {.thread.} =
  count(job.seq, job.k, job.first, job.last, job.table[])

proc threads(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = countProcessors()

proc tableOf(seq: string, k: int): Table =
  let positions = max(seq.len - k + 1, 0)
  let nt = threads()
  var tables = newSeq[Table](nt)
  var running = newSeq[Thread[Job]](nt)
  for t in 0 ..< nt:
    tables[t] = initTable(10)
    createThread(running[t], run, Job(seq: cast[ptr UncheckedArray[char]](unsafeAddr seq[0]), k: k,
      first: positions * t div nt, last: positions * (t + 1) div nt, table: addr tables[t]))
  joinThreads(running)
  result = move tables[0]
  for t in 1 ..< nt:
    result.addAll(tables[t])

proc frequencies(output: var string, seq: string, k: int) =
  let table = tableOf(seq, k)
  var entries: seq[(uint64, uint32)]
  for j in 0 ..< table.counts.len:
    if table.counts[j] != 0: entries.add((table.keys[j], table.counts[j]))
  entries.sort(proc (a, b: (uint64, uint32)): int =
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
  output.add($table.get(key) & "\t" & motif & "\n")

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
