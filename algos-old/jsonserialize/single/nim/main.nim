# jsonserialize, single-threaded, the plain algorithm of the single-thread table (see single/README.md),
# Nim version: a tree of ref nodes allocated one by one (objects: seq of (key, node) pairs; arrays:
# seq of nodes), written by a hand-written recursive serializer into a growing string, then a
# hand-written CRC-32 on a 256-entry table.
# 10 times, builds the document of n records and writes it in compact form; prints the size
# and the CRC-32 (IEEE) of the last text.
# Non vérifié : écrit sans toolchain Nim.
import std/[os, strutils]

type
  Kind = enum kBool, kInt, kFloat, kString, kArray, kObject
  Node = ref object
    case kind: Kind
    of kBool: b: bool
    of kInt: i: int64
    of kFloat: f: float64
    of kString: s: string
    of kArray: items: seq[Node]
    of kObject: members: seq[(string, Node)]

  Gen = object
    state: uint64

proc next(g: var Gen): uint64 =
  g.state = g.state * 6364136223846793005'u64 + 1442695040888963407'u64
  g.state shr 33

proc put(o: Node, key: string, v: Node) = o.members.add((key, v))

proc record(g: var Gen, i: uint64): Node =
  result = Node(kind: kObject)
  result.put("active", Node(kind: kBool, b: g.next() mod 2 == 0))
  result.put("big", Node(kind: kInt, i: int64(g.next() mod 1000000007'u64) * 1000))
  result.put("id", Node(kind: kInt, i: int64(i)))
  result.put("name", Node(kind: kString, s: "user-" & $(g.next() mod 1000000)))
  let depth = Node(kind: kObject)
  depth.put("value", Node(kind: kInt, i: int64(i mod 1000)))
  let nested = Node(kind: kObject)
  nested.put("depth", depth)
  result.put("nested", nested)
  result.put("note", Node(kind: kString, s: (if i mod 16 == 0: "line\n\"quoted\"\\end" else: "note " & $i)))
  let scores = Node(kind: kArray)
  for k in 0 ..< 4:
    scores.items.add Node(kind: kFloat, f: float64(2 * (g.next() mod 200000) + 1) / 4.0)
  result.put("scores", scores)
  let count = g.next() mod 4
  let tags = Node(kind: kArray)
  for k in 0'u64 ..< count:
    tags.items.add Node(kind: kString, s: "t" & $(g.next() mod 50))
  result.put("tags", tags)

proc build(n: uint64): Node =
  var g = Gen(state: 42)
  result = Node(kind: kObject)
  result.put("count", Node(kind: kInt, i: int64(n)))
  let records = Node(kind: kArray)
  for i in 0'u64 ..< n:
    records.items.add g.record(i)
  result.put("records", records)

const Hex = "0123456789abcdef"

proc writeString(output: var string, s: string) =
  output.add '"'
  for c in s:
    case c
    of '"': output.add "\\\""
    of '\\': output.add "\\\\"
    of '\n': output.add "\\n"
    of '\r': output.add "\\r"
    of '\t': output.add "\\t"
    of '\0' .. '\x08', '\x0B', '\x0C', '\x0E' .. '\x1F':
      output.add "\\u00"
      output.add Hex[ord(c) shr 4]
      output.add Hex[ord(c) and 15]
    else: output.add c
  output.add '"'

proc serialize(output: var string, n: Node) =
  case n.kind
  of kBool: output.add(if n.b: "true" else: "false")
  of kInt: output.add $n.i
  # $: the shortest text that reads back the same double, no exponent for these values.
  of kFloat: output.add $n.f
  of kString: output.writeString(n.s)
  of kArray:
    output.add '['
    for k, v in n.items:
      if k > 0: output.add ','
      output.serialize(v)
    output.add ']'
  of kObject:
    output.add '{'
    for k, m in n.members:
      if k > 0: output.add ','
      output.writeString(m[0])
      output.add ':'
      output.serialize(m[1])
    output.add '}'

proc main() =
  let n = if paramCount() > 0: uint64(parseBiggestUInt(paramStr(1))) else: 1000'u64
  var text = ""
  for round in 0 ..< 10:
    text = ""
    text.serialize(build(n))
  var table: array[256, uint32]
  for k in 0 ..< 256:
    var c = uint32(k)
    for j in 0 ..< 8:
      c = if (c and 1) != 0: 0xEDB88320'u32 xor (c shr 1) else: c shr 1
    table[k] = c
  var crc = 0xFFFFFFFF'u32
  for ch in text:
    crc = table[int((crc xor uint32(ord(ch))) and 0xFF)] xor (crc shr 8)
  echo "bytes=", text.len, " crc32=", crc xor 0xFFFFFFFF'u32

main()
