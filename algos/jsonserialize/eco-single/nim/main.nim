# jsonserialize, table eco-single (SPEC.md, annex A.6), Nim: std/json (§6.4: the standard library),
# used as its users use it: the document is built in its own types (fields declared in alphabetical
# order), converted with `%` (a JsonNode tree whose objects keep the field order) and written in
# compact form with `$`. 10 times: builds the document of n records (generator from state 42) and
# writes it. Prints the bytes of the 10 texts and the CRC-32 (IEEE, the single's: hand-written on a
# 256-entry table) of the last one.
# Not verified: written without a Nim toolchain.
import std/[json, os, strutils]

type
  # The document; `%` writes the fields in this order, the alphabetical one.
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

  # state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
  Gen = object
    state: uint64

proc next(g: var Gen): uint64 =
  g.state = g.state * 6364136223846793005'u64 + 1442695040888963407'u64
  g.state shr 33

proc record(g: var Gen, i: int): Record =
  # Record i, each draw in writing order (the count of tags before the tags).
  result.active = g.next() mod 2 == 0
  result.big = int64(g.next() mod 1000000007) * 1000
  result.id = int64(i)
  result.name = "user-" & $(g.next() mod 1000000)
  result.nested.depth.value = int64(i mod 1000)
  result.note = if i mod 16 == 0: "line\n\"quoted\"\\end" else: "note " & $i
  for k in 0 ..< 4:
    result.scores.add(float64(2 * (g.next() mod 200000) + 1) / 4.0)
  let count = int(g.next() mod 4)
  for k in 0 ..< count:
    result.tags.add("t" & $(g.next() mod 50))

proc build(n: int): Document =
  var g = Gen(state: 42)
  result.count = int64(n)
  for i in 0 ..< n:
    result.records.add(g.record(i))

proc crc32(text: string): uint32 =
  # CRC-32 (IEEE): the table of the reflected polynomial 0xEDB88320, then one step per byte.
  var table: array[256, uint32]
  for k in 0 ..< 256:
    var c = uint32(k)
    for j in 0 ..< 8:
      c = if (c and 1) != 0: 0xEDB88320'u32 xor (c shr 1) else: c shr 1
    table[k] = c
  var crc = 0xFFFFFFFF'u32
  for o in text:
    crc = table[int((crc xor uint32(ord(o))) and 0xFF)] xor (crc shr 8)
  crc xor 0xFFFFFFFF'u32

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 1000
  var bytes = 0
  var last = ""
  for r in 0 ..< 10:
    let document = build(n)
    var text = $(%document)
    bytes += text.len
    last = move(text)
  echo "bytes=", bytes, " crc32=", crc32(last)

main()
