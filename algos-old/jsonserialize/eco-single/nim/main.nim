# jsonserialize, single-threaded, table eco-single (see eco-single/README.md), Nim version: std/json
# of the standard library, used as its users use it: the document is built in its objects, then
# converted and written ($(%document)).
# 10 times, builds the document of n records and writes it in compact form; prints the size and
# the CRC-32 (IEEE) of the last text.
# Non vérifié : écrit sans toolchain Nim.
import std/[json, os, strutils]

type
  # The document of n records (eco-single/README.md); % writes the fields in this order.
  Depth = object
    value: int64
  Nested = object
    depth: Depth
  Record = object
    active: bool
    big: int64
    id: int64
    name: string
    nested: Nested
    note: string
    scores: seq[float64]
    tags: seq[string]
  Document = object
    count: int64
    records: seq[Record]

type Gen = object
  state: uint64

proc next(g: var Gen): uint64 =
  g.state = g.state * 6364136223846793005'u64 + 1442695040888963407'u64
  g.state shr 33

proc record(g: var Gen, i: uint64): Record =
  result.active = g.next() mod 2 == 0
  result.big = int64(g.next() mod 1000000007'u64) * 1000
  result.id = int64(i)
  result.name = "user-" & $(g.next() mod 1000000)
  result.nested.depth.value = int64(i mod 1000)
  result.note = if i mod 16 == 0: "line\n\"quoted\"\\end" else: "note " & $i
  for k in 0 ..< 4:
    result.scores.add float64(2 * (g.next() mod 200000) + 1) / 4.0
  let count = g.next() mod 4
  for k in 0'u64 ..< count:
    result.tags.add "t" & $(g.next() mod 50)

proc build(n: uint64): Document =
  var g = Gen(state: 42)
  result.count = int64(n)
  for i in 0'u64 ..< n:
    result.records.add g.record(i)

# The standard library has no CRC-32: the usual byte-wise table.
const CrcTable = block:
  var table: array[256, uint32]
  for k in 0 ..< 256:
    var c = uint32(k)
    for j in 0 ..< 8:
      c = if (c and 1) != 0: 0xEDB88320'u32 xor (c shr 1) else: c shr 1
    table[k] = c
  table

proc crc32(text: string): uint32 =
  var c = 0xFFFFFFFF'u32
  for ch in text:
    c = CrcTable[int((c xor uint32(ord(ch))) and 0xFF)] xor (c shr 8)
  c xor 0xFFFFFFFF'u32

proc main() =
  let n = if paramCount() > 0: uint64(parseBiggestUInt(paramStr(1))) else: 1000'u64
  var text = ""
  for round in 0 ..< 10:
    text = $(%build(n))
  echo "bytes=", text.len, " crc32=", crc32(text)

main()
