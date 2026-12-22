# regex-redux, multithreaded, the plain algorithm of the multi-thread table (see
# multi/README.md): the single-thread algorithm, whose ten tasks (task 0: the five replacements one
# after the other; tasks 1 to 9: the nine variant counts) are split into BENCH_CPU contiguous runs,
# one thread per run, created then joined once; reading and cleaning stay on the main thread.
# (std/re).


import std/[cpuinfo, os, re, strutils, typedthreads]

const Variants = [
  "agggtaaa|tttaccct", "[cgt]gggtaaa|tttaccc[acg]", "a[act]ggtaaa|tttacc[agt]t",
  "ag[act]gtaaa|tttac[agt]ct", "agg[act]taaa|ttta[agt]cct", "aggg[acg]aaa|ttt[cgt]ccct",
  "agggt[cgt]aa|tt[acg]accct", "agggta[cgt]a|t[acg]taccct", "agggtaa[cgt]|[acg]ttaccct"]
const Iub = [
  ("tHa[Nt]", "<4>"), ("aND|caN|Ha[DS]|WaS", "<3>"), ("a[NSt]|BY", "<2>"),
  ("<[^>]*>", "|"), ("\\|[^|][^|]*\\|", "-")]

proc count(pattern: string, sequence: string): int =
  let r = re(pattern)
  var pos = 0
  while pos <= sequence.len:
    let (first, last) = sequence.findBounds(r, pos)
    if first < 0: break
    inc result
    pos = if last >= first: last + 1 else: first + 1

proc substitute(pattern, replacement, sequence: string): string =
  sequence.replace(re(pattern), replacement)

# Task 0: the five replacements, one after the other; task i (1 to 9): variant i - 1.
proc task(i: int, sequence: string): int {.gcsafe.} =
  if i == 0:
    var s = sequence
    for (pattern, replacement) in Iub:
      s = substitute(pattern, replacement, s)
    s.len
  else:
    count(Variants[i - 1], sequence)

type Job = object
  sequence: ptr string
  results: ptr array[10, int]
  first, last: int

proc run(job: Job) {.thread.} =
  for i in job.first ..< job.last:
    job.results[i] = task(i, job.sequence[])

proc threads(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = countProcessors()

let input = stdin.readAll()
let sequence = substitute(">.*\n|\n", "", input)
var results: array[10, int]
let nt = threads()
var running = newSeq[Thread[Job]](nt)
for t in 0 ..< nt:
  createThread(running[t], run, Job(sequence: unsafeAddr sequence, results: addr results,
    first: 10 * t div nt, last: 10 * (t + 1) div nt))
joinThreads(running)
var output = ""
for i, v in Variants: output.add(v & " " & $results[i + 1] & "\n")
output.add("\n" & $input.len & "\n" & $sequence.len & "\n" & $results[0] & "\n")
stdout.write(output)
