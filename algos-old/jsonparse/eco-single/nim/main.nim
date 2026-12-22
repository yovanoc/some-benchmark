# jsonparse, single-threaded, table eco-single (see eco-single/README.md), Nim version: std/json of
# the standard library, used as its users use it: the text is parsed and converted into the objects
# of the document (parseJson(text).to(Document)), then walked.
# Builds the document of n records, writes it once, then parses the text 10 times and walks each
# document; prints the size of the text and the totals of the last walk.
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

# Bytes of the member names of each object.
const
  DocumentKeys = uint64("count".len + "records".len)
  RecordKeys = uint64("active".len + "big".len + "id".len + "name".len + "nested".len + "note".len +
    "scores".len + "tags".len)
  NestedKeys = uint64("depth".len)
  DepthKeys = uint64("value".len)

type Walk = object
  objects, arrays, strings, stringBytes, trues: uint64
  integers, quarters: int64

proc document(w: var Walk, d: Document) =
  inc w.objects
  inc w.arrays
  w.stringBytes += DocumentKeys
  w.integers += d.count
  for r in d.records:
    w.objects += 3 # the record, nested and depth
    w.arrays += 2 # scores and tags
    w.stringBytes += RecordKeys + NestedKeys + DepthKeys
    if r.active:
      inc w.trues
    w.integers += r.big + r.id + r.nested.depth.value
    w.strings += 2 + uint64(r.tags.len)
    w.stringBytes += uint64(r.name.len + r.note.len)
    for s in r.scores:
      w.quarters += int64(s * 4.0)
    for t in r.tags:
      w.stringBytes += uint64(t.len)

proc main() =
  let n = if paramCount() > 0: uint64(parseBiggestUInt(paramStr(1))) else: 1000'u64
  let text = $(%build(n))
  var last: Walk
  for round in 0 ..< 10:
    let d = parseJson(text).to(Document)
    var w: Walk
    w.document(d)
    last = w
  echo "bytes=", text.len, " objects=", last.objects, " arrays=", last.arrays, " strings=", last.strings,
    " stringBytes=", last.stringBytes, " trues=", last.trues, " integers=", last.integers,
    " quarters=", last.quarters

main()
