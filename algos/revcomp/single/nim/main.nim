# reverse-complement, single table (SPEC.md, annex A.12): the whole standard input read into one
# string by readAll, then taken line by line. A header line is written as is; the lines of a
# sequence are compacted in place in that string, end to end without their newlines, right after
# their header line. At the next header and at the end, the sequence is complemented through the
# 256-entry COMP table, one lookup per nucleotide read from its end, into an output string of lines
# of 60, written in one write (stdout of the libc). One thread.

import std/strutils

const LINE = 60

var comp: array[256, char]

# Output lines first..last-1 of the reverse complement of dna.
proc fill(dna: openArray[char], output: var openArray[char], first, last: int) =
  let n = dna.len
  for l in first ..< last:
    let stop = min(LINE * (l + 1), n)
    for i in LINE * l ..< stop:
      output[i + l] = comp[ord(dna[n - 1 - i])]
    output[stop + l] = '\n'

proc flush(dna: openArray[char]) =
  let lines = (dna.len + LINE - 1) div LINE
  var output = newStringUninit(dna.len + lines)
  fill(dna, output, 0, lines)
  stdout.write(output)

proc main() =
  const Nucleotides = "ACBDGHKMNSRUTWVYacbdghkmnsrutwvy"
  const Complements = "TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR"
  for i in 0 ..< 256: comp[i] = chr(i)
  for i in 0 ..< Nucleotides.len: comp[ord(Nucleotides[i])] = Complements[i]
  var input = stdin.readAll()
  # The sequence being read, compacted in input[start ..< stop]; start < 0 before the first
  # header line.
  var start = -1
  var stop = 0
  var pos = 0
  while pos < input.len:
    var eol = input.find('\n', pos)
    if eol < 0: eol = input.len
    let next = min(eol + 1, input.len)
    if input[pos] == '>':
      if start >= 0: flush(input.toOpenArray(start, stop - 1))
      stdout.write(input[pos ..< next])
      start = next
      stop = next
    elif start >= 0:
      moveMem(addr input[stop], addr input[pos], eol - pos)
      stop += eol - pos
    pos = next
  if start >= 0: flush(input.toOpenArray(start, stop - 1))
  stdout.flushFile()

main()
