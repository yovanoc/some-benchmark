# k-nucleotide, eco-single table (SPEC.md, annex A.7), one thread: the sequence THREE is read from
# standard input, each letter converted once to a code 0-3. For each length k, the key of every
# k-mer is recomputed at each position by a loop of k (key * 4 + code, 64 bits) and counted in the
# standard hash table of the language, Table[uint64, uint32] of std/tables with its default hash.
# Prints the frequencies of the 1-mers and 2-mers, then for each of 5 motifs its count and the
# number of keys of its table.
# Not verified: written without a Nim toolchain.

import std/[algorithm, strutils, tables]

proc code(c: char): uint8 =
  case c
  of 'A', 'a': result = 0
  of 'C', 'c': result = 1
  of 'G', 'g': result = 2
  of 'T', 't': result = 3
  else: raise newException(ValueError, "not a nucleotide: " & c)

proc count(dna: openArray[uint8], k, first, last: int, table: var Table[uint64, uint32]) =
  for i in first ..< last:
    var key = 0'u64
    for j in 0 ..< k:
      key = key * 4 + uint64(dna[i + j])
    table.mgetOrPut(key, 0) += 1

proc tableOf(dna: openArray[uint8], k: int): Table[uint64, uint32] =
  result = initTable[uint64, uint32]()
  count(dna, k, 0, max(dna.len - k + 1, 0), result)

proc byCount(a, b: (uint64, uint32)): int =
  ## By count, decreasing, then by key, increasing (the alphabetical order of the k-mers).
  if a[1] != b[1]: cmp(b[1], a[1]) else: cmp(a[0], b[0])

proc frequencies(dna: openArray[uint8], k: int) =
  let table = tableOf(dna, k)
  var entries: seq[(uint64, uint32)]
  for key, n in table.pairs: entries.add((key, n))
  entries.sort(byCount)
  let total = float64(dna.len - k + 1)
  for e in entries:
    var text = newString(k)
    for j in 0 ..< k: text[j] = "ACGT"[int((e[0] shr (2 * (k - 1 - j))) and 3)]
    stdout.write(text, " ", formatFloat(100.0 * float64(e[1]) / total, ffDecimal, 3), "\n")
  stdout.write("\n")

proc occurrences(dna: openArray[uint8], motif: string) =
  let table = tableOf(dna, motif.len)
  var key = 0'u64
  for c in motif: key = key * 4 + uint64(code(c))
  stdout.write($table.getOrDefault(key, 0), "\t", motif, "\t", $table.len, "\n")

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
  let dna = readSequence()
  frequencies(dna, 1)
  frequencies(dna, 2)
  for motif in ["GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"]:
    occurrences(dna, motif)

main()
