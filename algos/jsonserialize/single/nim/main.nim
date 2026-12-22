# jsonserialize, table single (SPEC.md, annex A.6), Nim, no library. 10 times: builds the document
# of n records (generator from state 42) as a tree of `ref object` nodes allocated one by one (the
# default memory management, ORC; objects: seq of (key, node) pairs in insertion order, arrays: seq
# of nodes, every seq born empty), writes it with a hand-written recursive serializer into a string
# born empty (strings escaped by hand, numbers through `$`: for a float, the shortest text that
# reads back the same double, without exponent here), then drops the tree. Prints the bytes of the
# 10 texts and the CRC-32 (IEEE, hand-written on a 256-entry table) of the last one.
# Not verified: written without a Nim toolchain.
import std/[os, strutils]

type
  Kind = enum
    kBool, kInt, kFloat, kString, kArray, kObject

  # A node, allocated one by one.
  Node = ref object
    case kind: Kind
    of kBool: b: bool
    of kInt: i: int64
    of kFloat: f: float64
    of kString: s: string
    of kArray: elems: seq[Node]
    of kObject: members: seq[(string, Node)] # insertion order, no hash table

  # state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
  Gen = object
    state: uint64

proc next(g: var Gen): uint64 =
  g.state = g.state * 6364136223846793005'u64 + 1442695040888963407'u64
  g.state shr 33

proc record(g: var Gen, i: int): Node =
  # Record i, members in alphabetical order, each draw in writing order (the count of tags before
  # the tags).
  result = Node(kind: kObject)
  result.members.add(("active", Node(kind: kBool, b: g.next() mod 2 == 0)))
  result.members.add(("big", Node(kind: kInt, i: int64(g.next() mod 1000000007) * 1000)))
  result.members.add(("id", Node(kind: kInt, i: int64(i))))
  result.members.add(("name", Node(kind: kString, s: "user-" & $(g.next() mod 1000000))))
  let depth = Node(kind: kObject)
  depth.members.add(("value", Node(kind: kInt, i: int64(i mod 1000))))
  let nested = Node(kind: kObject)
  nested.members.add(("depth", depth))
  result.members.add(("nested", nested))
  let note = if i mod 16 == 0: "line\n\"quoted\"\\end" else: "note " & $i
  result.members.add(("note", Node(kind: kString, s: note)))
  let scores = Node(kind: kArray)
  for k in 0 ..< 4:
    scores.elems.add(Node(kind: kFloat, f: float64(2 * (g.next() mod 200000) + 1) / 4.0))
  result.members.add(("scores", scores))
  let count = int(g.next() mod 4)
  let tags = Node(kind: kArray)
  for k in 0 ..< count:
    tags.elems.add(Node(kind: kString, s: "t" & $(g.next() mod 50)))
  result.members.add(("tags", tags))

proc build(n: int): Node =
  var g = Gen(state: 42)
  let records = Node(kind: kArray)
  for i in 0 ..< n:
    records.elems.add(g.record(i))
  result = Node(kind: kObject)
  result.members.add(("count", Node(kind: kInt, i: int64(n))))
  result.members.add(("records", records))

const Hex = "0123456789abcdef"

proc jsonString(output: var string, s: string) =
  # \" \\ \n \r \t, \u00xx for the other bytes under 0x20, the rest as is.
  output.add('"')
  for c in s:
    case c
    of '"': output.add("\\\"")
    of '\\': output.add("\\\\")
    of '\n': output.add("\\n")
    of '\r': output.add("\\r")
    of '\t': output.add("\\t")
    of '\0' .. '\x08', '\x0B', '\x0C', '\x0E' .. '\x1F':
      output.add("\\u00")
      output.add(Hex[ord(c) shr 4])
      output.add(Hex[ord(c) and 15])
    else: output.add(c)
  output.add('"')

proc serialize(output: var string, n: Node) =
  # `$` of a float: the shortest text that reads back the same double, never an exponent here.
  case n.kind
  of kBool: output.add(if n.b: "true" else: "false")
  of kInt: output.add($n.i)
  of kFloat: output.add($n.f)
  of kString: output.jsonString(n.s)
  of kArray:
    output.add('[')
    for k in 0 ..< n.elems.len:
      if k > 0: output.add(',')
      output.serialize(n.elems[k])
    output.add(']')
  of kObject:
    output.add('{')
    for k in 0 ..< n.members.len:
      if k > 0: output.add(',')
      output.jsonString(n.members[k][0])
      output.add(':')
      output.serialize(n.members[k][1])
    output.add('}')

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
    let tree = build(n)
    var text = ""
    text.serialize(tree)
    bytes += text.len
    last = move(text)
  echo "bytes=", bytes, " crc32=", crc32(last)

main()
