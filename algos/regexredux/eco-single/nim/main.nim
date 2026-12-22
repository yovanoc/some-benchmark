# regexredux, écosystème, eco-single (SPEC.md, annex A.11), with the Nimble package regex
# (nim-regex, SPEC.md §6.4; default options), each pattern compiled at run time where it is used
# (re2 on a run-time string, never on a static one): the whole standard input is read, the headers
# and newlines removed (">.*\n|\n" replaced by nothing), then the ten tasks run one after the other
# on that sequence: tasks 1 to 9 count the non-overlapping matches of the nine variants, task 0
# applies the five IUB replacements one after the other and keeps the final length. One thread.

import regex

const Variants = [
  "agggtaaa|tttaccct", "[cgt]gggtaaa|tttaccc[acg]", "a[act]ggtaaa|tttacc[agt]t",
  "ag[act]gtaaa|tttac[agt]ct", "agg[act]taaa|ttta[agt]cct", "aggg[acg]aaa|ttt[cgt]ccct",
  "agggt[cgt]aa|tt[acg]accct", "agggta[cgt]a|t[acg]taccct", "agggtaa[cgt]|[acg]ttaccct"]
const Iub = [
  ("tHa[Nt]", "<4>"), ("aND|caN|Ha[DS]|WaS", "<3>"), ("a[NSt]|BY", "<2>"),
  ("<[^>]*>", "|"), (r"\|[^|][^|]*\|", "-")]

proc countMatches(pattern, s: string): int =
  for bounds in s.findAllBounds(re2(pattern)):
    inc result

proc substitute(pattern, replacement, s: string): string =
  s.replace(re2(pattern), replacement)

# Task 0: the length after the five IUB replacements; task i (1 to 9): the matches of variant i - 1.
proc runTask(i: int, sequence: string): int =
  if i > 0:
    return countMatches(Variants[i - 1], sequence)
  # The first replacement reads the sequence itself: `var s = sequence` would copy it.
  var s = substitute(Iub[0][0], Iub[0][1], sequence)
  for k in 1 ..< Iub.len:
    s = substitute(Iub[k][0], Iub[k][1], s)
  result = s.len

let input = stdin.readAll()
let sequence = substitute(">.*\n|\n", "", input)
var results: array[10, int]
for i in 1 ..< 10: results[i] = runTask(i, sequence)
results[0] = runTask(0, sequence)
var output = ""
for i in 1 ..< 10: output.add(Variants[i - 1] & " " & $results[i] & "\n")
output.add("\n" & $input.len & "\n" & $sequence.len & "\n" & $results[0] & "\n")
stdout.write(output)
