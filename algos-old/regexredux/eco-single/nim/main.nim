# regex-redux, single-threaded, the plain algorithm of the single-thread table (see
# single/README.md): the whole standard input read, the headers and newlines removed, the nine
# variants counted, then the five replacements applied one after the other, with the standard
# regular expressions of the language
# (std/re).

import std/re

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
proc task(i: int, sequence: string): int =
  if i == 0:
    var s = sequence
    for (pattern, replacement) in Iub:
      s = substitute(pattern, replacement, s)
    s.len
  else:
    count(Variants[i - 1], sequence)

let input = stdin.readAll()
let sequence = substitute(">.*\n|\n", "", input)
var results: array[10, int]
for i in 1 ..< 10: results[i] = task(i, sequence)
results[0] = task(0, sequence)
var output = ""
for i, v in Variants: output.add(v & " " & $results[i + 1] & "\n")
output.add("\n" & $input.len & "\n" & $sequence.len & "\n" & $results[0] & "\n")
stdout.write(output)
