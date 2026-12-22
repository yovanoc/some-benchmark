# jsonparse, table eco-single (SPEC.md, annex A.5), Nim: std/json (§6.4: the standard library), used
# as its users use it, with its typed deserialization (§6.1): parseJson(text).to(Document), whose
# strings are copies owned by the values. Builds the document of n records in its own types (fields
# declared in alphabetical order) and writes it once in compact form (`%` then `$`), then 10 times:
# parses the text into a new Document, walks its fields in document order (the name of a member is
# that of its field) and drops it. Prints the length of the text and the counters summed over the
# 10 walks.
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

type Counters = object
  objects, arrays, strings, stringBytes, trues: int
  integers, quarters: int64

proc visit[T](c: var Counters, v: T) =
  ## A value of the document: an object is a JSON object whose members are its fields in document
  ## order, the name of a member that of its field; a seq is an array.
  when T is object:
    inc c.objects
    for name, field in v.fieldPairs:
      c.stringBytes += name.len
      c.visit(field)
  elif T is string:
    inc c.strings
    c.stringBytes += v.len
  elif T is seq:
    inc c.arrays
    for e in v:
      c.visit(e)
  elif T is int64:
    c.integers += v
  elif T is float64:
    c.quarters += int64(v * 4.0)  # the conversion truncates toward zero
  elif T is bool:
    if v: inc c.trues
  else:
    {.error: "not a type of the document".}

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 1000
  let text = $(%build(n))  # `$` of a JsonNode: the compact form
  var c: Counters
  for _ in 0 ..< 10:
    let doc = parseJson(text).to(Document)
    c.visit(doc)
    # the JsonNode tree and the document are freed here, at the end of their scope
  echo "bytes=", 10 * text.len, " objects=", c.objects, " arrays=", c.arrays, " strings=", c.strings,
    " stringBytes=", c.stringBytes, " trues=", c.trues, " integers=", c.integers,
    " quarters=", c.quarters

main()
