# reverse-complement, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table,
# the single-thread algorithm, whose complement of each sequence is split into BENCH_CPU contiguous
# runs of output lines, one thread per run, created then joined for every sequence; reading,
# gathering and writing stay on the main thread. Three sequences and a run dominated by input and
# output: a pool gains nothing here, the program is the one of the multi-thread table.

import std/[cpuinfo, os, strutils, typedthreads]

const LINE = 60

var comp: array[256, char]

proc fill(seq: ptr UncheckedArray[char], len: int, output: ptr UncheckedArray[char], first, last: int) {.gcsafe.} =
  for l in first ..< last:
    let stop = min((l + 1) * LINE, len)
    for i in l * LINE ..< stop:
      output[i + l] = comp[ord(seq[len - 1 - i])]
    output[stop + l] = '\n'

type Job = object
  seq, output: ptr UncheckedArray[char]
  len, first, last: int

proc run(job: Job) {.thread.} =
  fill(job.seq, job.len, job.output, job.first, job.last)

proc threads(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = countProcessors()

proc flush(seq: var string, len: int) =
  let lines = (len + LINE - 1) div LINE
  var output = newString(len + lines)
  if lines > 0:
    let nt = threads()
    var running = newSeq[Thread[Job]](nt)
    for t in 0 ..< nt:
      createThread(running[t], run, Job(seq: cast[ptr UncheckedArray[char]](addr seq[0]),
        output: cast[ptr UncheckedArray[char]](addr output[0]), len: len,
        first: lines * t div nt, last: lines * (t + 1) div nt))
    joinThreads(running)
    discard stdout.writeBuffer(addr output[0], output.len)

for i in 0 ..< 256: comp[i] = chr(i)
const From = "ACBDGHKMNSRUTWVYacbdghkmnsrutwvy"
const To = "TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR"
for i in 0 ..< From.len: comp[ord(From[i])] = To[i]
let input = stdin.readAll()
var seq = newString(input.len)
var len = 0
var started = false
var pos = 0
while pos < input.len:
  var stop = input.find('\n', pos)
  if stop < 0: stop = input.len
  if input[pos] == '>':
    if started: flush(seq, len)
    started = true
    len = 0
    discard stdout.writeBuffer(unsafeAddr input[pos], min(stop + 1, input.len) - pos)
  elif stop > pos:
    copyMem(addr seq[len], unsafeAddr input[pos], stop - pos)
    len += stop - pos
  pos = stop + 1
if started: flush(seq, len)
stdout.flushFile()
