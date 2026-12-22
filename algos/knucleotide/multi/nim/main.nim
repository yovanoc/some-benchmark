# k-nucleotide, multi table (SPEC.md, annex A.7): the algorithm of the single table, whose count of
# each length k is split into T = BENCH_CPU contiguous blocks of positions, one standard thread per
# block (std/typedthreads: createThread, then joinThreads, for every k), each counting into its own
# table; the main thread then adds the occupied slots of tables 1..T-1, in slot order, into
# table 0. The sequence THREE is read from standard input, each letter converted once to a code
# 0-3; the key of every k-mer is recomputed at each position by a loop of k (key * 4 + code,
# 64 bits). The hash table is the one the annex imposes, written here: open addressing, uint64 keys
# and uint32 counts in two seqs, capacity 1024 at first, multiplicative hash, linear probing,
# doubled when more than half full. Prints the frequencies of the 1-mers and 2-mers, then for each
# of 5 motifs its count and the number of keys of its table.
# Not verified: written without a Nim toolchain.

import std/[algorithm, cpuinfo, os, strutils, typedthreads]

type Table = object
  ## A slot is empty when its count is 0: every key held has been counted at least once.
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
  if t.size * 2 > mask + 1:  # more than half full: double, reinsert every entry in slot order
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

proc code(c: char): uint8 =
  case c
  of 'A', 'a': result = 0
  of 'C', 'c': result = 1
  of 'G', 'g': result = 2
  of 'T', 't': result = 3
  else: raise newException(ValueError, "not a nucleotide: " & c)

proc count(dna: openArray[uint8], k, first, last: int, table: var Table) =
  for i in first ..< last:
    var key = 0'u64
    for j in 0 ..< k:
      key = key * 4 + uint64(dna[i + j])
    table.add(key, 1)

proc threadCount(): int =
  ## BENCH_CPU when it holds a positive number, else the number of logical processors.
  try:
    result = parseInt(getEnv("BENCH_CPU"))
  except ValueError:
    result = 0
  if result <= 0:
    result = max(countProcessors(), 1)

type Job = object
  ## One block of positions, counted by one thread into its own table.
  dna: ptr seq[uint8]
  k, first, last: int
  table: ptr Table

proc run(job: Job) {.thread.} =
  job.table[] = initTable(10)
  count(job.dna[], job.k, job.first, job.last, job.table[])

proc tableOf(dna: ptr seq[uint8], k, nt: int): Table =
  let positions = max(dna[].len - k + 1, 0)
  var tables = newSeq[Table](nt)
  var workers = newSeq[Thread[Job]](nt)
  for t in 0 ..< nt:
    createThread(workers[t], run, Job(dna: dna, k: k, first: positions * t div nt,
      last: positions * (t + 1) div nt, table: addr tables[t]))
  joinThreads(workers)
  result = move tables[0]
  for t in 1 ..< nt:
    for j in 0 ..< tables[t].counts.len:
      if tables[t].counts[j] != 0: result.add(tables[t].keys[j], tables[t].counts[j])

proc byCount(a, b: (uint64, uint32)): int =
  ## By count, decreasing, then by key, increasing (the alphabetical order of the k-mers).
  if a[1] != b[1]: cmp(b[1], a[1]) else: cmp(a[0], b[0])

proc frequencies(dna: ptr seq[uint8], k, nt: int) =
  let table = tableOf(dna, k, nt)
  var entries: seq[(uint64, uint32)]
  for j in 0 ..< table.counts.len:
    if table.counts[j] != 0: entries.add((table.keys[j], table.counts[j]))
  entries.sort(byCount)
  let total = float64(dna[].len - k + 1)
  for e in entries:
    var text = newString(k)
    for j in 0 ..< k: text[j] = "ACGT"[int((e[0] shr (2 * (k - 1 - j))) and 3)]
    stdout.write(text, " ", formatFloat(100.0 * float64(e[1]) / total, ffDecimal, 3), "\n")
  stdout.write("\n")

proc occurrences(dna: ptr seq[uint8], motif: string, nt: int) =
  let table = tableOf(dna, motif.len, nt)
  var key = 0'u64
  for c in motif: key = key * 4 + uint64(code(c))
  stdout.write($table.get(key), "\t", motif, "\t", $table.size, "\n")

proc readSequence(): seq[uint8] =
  ## The lines after the one that starts with ">THREE", up to the next '>' line, as codes 0-3.
  let input = stdin.readAll()
  result = newSeqOfCap[uint8](input.len)
  var inside = false
  var pos = 0
  while pos < input.len:
    var eol = input.find('\n', pos)
    if eol < 0: eol = input.len
    if input[pos] == '>':
      if inside: break
      inside = input.continuesWith(">THREE", pos)
    elif inside:
      for i in pos ..< eol: result.add(code(input[i]))
    pos = eol + 1

proc main() =
  let nt = threadCount()
  var dna = readSequence()
  frequencies(addr dna, 1, nt)
  frequencies(addr dna, 2, nt)
  for motif in ["GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"]:
    occurrences(addr dna, motif, nt)

main()
