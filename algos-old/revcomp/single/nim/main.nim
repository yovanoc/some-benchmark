# reverse-complement, single-threaded, the plain algorithm of the single-thread table (see
# single/README.md): the whole standard input read into memory, each sequence gathered without its
# newlines, then complemented one byte at a time through a 256-entry table, from the end, into an
# output buffer of lines of 60, written with one writeBuffer.

import std/strutils

const LINE = 60

var comp: array[256, char]

proc fill(seq: ptr UncheckedArray[char], len: int, output: ptr UncheckedArray[char], first, last: int) =
  for l in first ..< last:
    let stop = min((l + 1) * LINE, len)
    for i in l * LINE ..< stop:
      output[i + l] = comp[ord(seq[len - 1 - i])]
    output[stop + l] = '\n'

proc flush(seq: var string, len: int) =
  let lines = (len + LINE - 1) div LINE
  var output = newString(len + lines)
  if lines > 0:
    fill(cast[ptr UncheckedArray[char]](addr seq[0]), len, cast[ptr UncheckedArray[char]](addr output[0]), 0, lines)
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
