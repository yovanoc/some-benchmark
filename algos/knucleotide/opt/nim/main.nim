# k-nucleotide, opt table (SPEC.md, section 5.4 and annex A.7): the algorithm and the hash table of
# the single table, with two families of section 5.4.
# - Family 1, standard threads with a free split: the positions of each of the 7 tables (the
#   frequencies of k = 1 and 2, then the 5 motifs) are cut into BENCH_CPU contiguous blocks, each
#   counted into its own table. BENCH_CPU threads (std/typedthreads) take the 7 x BENCH_CPU blocks
#   one by one from an atomic counter (std/atomics), the largest k first. The thread that finishes
#   the last block of a table adds the occupied slots of its blocks 1..BENCH_CPU-1, in slot order,
#   into block 0 (as the multi table does), while the other threads go on counting; the main
#   thread then prints the 7 tables in order.
# - Family 2: k is a static parameter of the counting loop, so that the compiler specializes the
#   loop of k of each table.
# The sequence THREE is read from standard input, each letter converted once to a code 0-3; the
# key of every k-mer is recomputed at each position by a loop of k (key * 4 + code, 64 bits). The
# hash table is the one the annex imposes, written here: open addressing, uint64 keys and uint32
# counts in two seqs, capacity 1024 at first, multiplicative hash, linear probing, doubled when
# more than half full.
# Not verified: written without a Nim toolchain.

import std/[algorithm, atomics, cpuinfo, os, strutils, typedthreads]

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

proc countK(dna: openArray[uint8], k: static int, first, last: int, table: var Table) =
  for i in first ..< last:
    var key = 0'u64
    for j in 0 ..< k:
      key = key * 4 + uint64(dna[i + j])
    table.add(key, 1)

proc count(dna: openArray[uint8], k, first, last: int, table: var Table) =
  case k
  of 1: countK(dna, 1, first, last, table)
  of 2: countK(dna, 2, first, last, table)
  of 3: countK(dna, 3, first, last, table)
  of 4: countK(dna, 4, first, last, table)
  of 6: countK(dna, 6, first, last, table)
  of 12: countK(dna, 12, first, last, table)
  of 18: countK(dna, 18, first, last, table)
  else: raiseAssert "no table of length " & $k

proc byCount(a, b: (uint64, uint32)): int =
  ## By count, decreasing, then by key, increasing (the alphabetical order of the k-mers).
  if a[1] != b[1]: cmp(b[1], a[1]) else: cmp(a[0], b[0])

proc frequencies(table: Table, seqLen, k: int) =
  var entries: seq[(uint64, uint32)]
  for j in 0 ..< table.counts.len:
    if table.counts[j] != 0: entries.add((table.keys[j], table.counts[j]))
  entries.sort(byCount)
  let total = float64(seqLen - k + 1)
  for e in entries:
    var text = newString(k)
    for j in 0 ..< k: text[j] = "ACGT"[int((e[0] shr (2 * (k - 1 - j))) and 3)]
    stdout.write(text, " ", formatFloat(100.0 * float64(e[1]) / total, ffDecimal, 3), "\n")
  stdout.write("\n")

proc occurrences(table: Table, motif: string) =
  var key = 0'u64
  for c in motif: key = key * 4 + uint64(code(c))
  stdout.write($table.get(key), "\t", motif, "\t", $table.size, "\n")

const
  motifs = ["GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"]
  taskK = [1, 2, 3, 4, 6, 12, 18]  # the 7 tables in output order, with their length k

type Shared = object
  dna: seq[uint8]
  nt: int
  blocks: seq[Table]  # block b of table task: blocks[task * nt + b]; block 0 gets the merge
  left: array[7, Atomic[int]]  # the blocks of each table not counted yet
  next: Atomic[int]  # the next block to count, in the order: largest k first

proc worker(s: ptr Shared) {.thread.} =
  let nt = s.nt
  while true:
    let n = s.next.fetchAdd(1, moRelaxed)
    if n >= 7 * nt: break
    let task = 6 - n div nt
    let b = n mod nt
    let k = taskK[task]
    let positions = max(s.dna.len - k + 1, 0)
    var table = initTable(10)
    count(s.dna, k, positions * b div nt, positions * (b + 1) div nt, table)
    s.blocks[task * nt + b] = move table
    # moAcquireRelease: the thread of the last block sees the tables stored by the others.
    if s.left[task].fetchSub(1, moAcquireRelease) > 1: continue
    for o in 1 ..< nt:
      let other = move s.blocks[task * nt + o]
      for j in 0 ..< other.counts.len:
        if other.counts[j] != 0: s.blocks[task * nt].add(other.keys[j], other.counts[j])

proc threadCount(): int =
  ## BENCH_CPU when it holds a positive number, else the number of logical processors.
  try:
    result = parseInt(getEnv("BENCH_CPU"))
  except ValueError:
    result = 0
  if result <= 0:
    result = max(countProcessors(), 1)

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
  var shared: Shared
  let nt = threadCount()
  shared.nt = nt
  shared.dna = readSequence()
  shared.blocks = newSeq[Table](7 * nt)
  for task in 0 ..< 7: shared.left[task].store(nt, moRelaxed)
  var workers = newSeq[Thread[ptr Shared]](nt)
  for t in 0 ..< nt: createThread(workers[t], worker, addr shared)
  joinThreads(workers)
  for task in 0 ..< 7:
    if task < 2: frequencies(shared.blocks[task * nt], shared.dna.len, taskK[task])
    else: occurrences(shared.blocks[task * nt], motifs[task - 2])

main()
