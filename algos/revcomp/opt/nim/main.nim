# reverse-complement, opt table (SPEC.md §5.4, annex A.12): a copy of the multi program, as §5.4
# allows when no family gains 3 %; the trials and their measurements are in JOURNAL.md. Filling
# and writing a sequence while the main thread compacts the next (family 1) took 1.012 × the
# multi's time on the bench machine: the time goes to reading and writing, and three sequences
# leave little to overlap (the same in C# and Tenor, JOURNAL.md). There is no structure to
# lay out, no call to inline and nothing allocated per item. The multi's description follows.
#
# reverse-complement, multi table (SPEC.md, annex A.12): the single program's algorithm (the whole
# input read into one string by readAll, each sequence compacted in place after its header line,
# one COMP lookup per nucleotide read from the end, each sequence written in one write), with the
# output of each sequence filled by T threads (BENCH_CPU, std/typedthreads, created then joined for
# each sequence), thread t taking the contiguous output lines L*t/T to L*(t+1)/T. Reading,
# splitting into lines and writing stay on the main thread.

import std/[cpuinfo, os, strutils, typedthreads]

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

type Job = object
  input, output: ptr string # the sequence is input[start ..< stop]
  start, stop, first, last: int

proc run(job: Job) {.thread.} =
  fill(job.input[].toOpenArray(job.start, job.stop - 1), job.output[], job.first, job.last)

# BENCH_CPU when it holds a positive integer, else the number of logical processors.
proc threads(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = max(countProcessors(), 1)

proc flush(input: var string, start, stop, nt: int) =
  let lines = (stop - start + LINE - 1) div LINE
  var output = newStringUninit(stop - start + lines)
  var workers = newSeq[Thread[Job]](nt)
  for t in 0 ..< nt:
    createThread(workers[t], run, Job(input: addr input, output: addr output, start: start,
      stop: stop, first: lines * t div nt, last: lines * (t + 1) div nt))
  joinThreads(workers)
  stdout.write(output)

proc main() =
  let nt = threads()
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
      if start >= 0: flush(input, start, stop, nt)
      stdout.write(input[pos ..< next])
      start = next
      stop = next
    elif start >= 0:
      moveMem(addr input[stop], addr input[pos], eol - pos)
      stop += eol - pos
    pos = next
  if start >= 0: flush(input, start, stop, nt)
  stdout.flushFile()

main()
