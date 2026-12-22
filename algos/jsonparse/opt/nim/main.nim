# jsonparse, table opt (SPEC.md §5.4 and annex A.5), Nim, no library. The single's algorithm: the
# program writes the document of n records itself as compact JSON (members in alphabetical order,
# every string through an escaping function, numbers in the standard library's shortest form), then
# 10 times, one round after the other: parses the text with a hand-written recursive-descent parser
# (one proc per kind of value) into a tree of nodes allocated one by one (`ref object`, an object
# variant; objects: seq of (key, node) pairs in text order, arrays: seq of nodes, strings decoded
# into their own buffer), walks the tree recursively and drops it (freed by ORC at the end of its
# scope). Prints the length of the text and the counters summed over the 10 walks.
# Two features of §5.4:
# - family 1: the walk of an array of at least parMin elements (the records) is split into
#   BENCH_CPU contiguous blocks, each walked by its own thread (std/typedthreads), and their counters
#   are added. The parser stays sequential, and the main thread drops the tree, as in the single;
# - family 7: Node is {.acyclic.}, so that ORC leaves the nodes out of its cycle collector.
import std/[cpuinfo, os, parseutils, strutils, typedthreads, unicode]

# ---- Writing the document ----

type Gen = object
  state: uint64

proc next(g: var Gen): uint64 =
  ## state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
  g.state = g.state * 6364136223846793005'u64 + 1442695040888963407'u64
  g.state shr 33

const hexDigits = "0123456789abcdef"

proc putStr(b: var string, s: string) =
  ## A JSON string: \" \\ \n \r \t, \u00xx for the other control characters.
  b.add '"'
  for c in s:
    case c
    of '"': b.add "\\\""
    of '\\': b.add "\\\\"
    of '\n': b.add "\\n"
    of '\r': b.add "\\r"
    of '\t': b.add "\\t"
    of '\0' .. '\x08', '\x0B', '\x0C', '\x0E' .. '\x1F':
      b.add "\\u00"
      b.add hexDigits[ord(c) shr 4]
      b.add hexDigits[ord(c) and 15]
    else: b.add c
  b.add '"'

proc key(b: var string, before: char, name: string) =
  ## The byte before a member ('{' or ','), its name and the colon.
  b.add before
  b.putStr name
  b.add ':'

proc record(b: var string, g: var Gen, i: int) =
  ## Record i, each draw of the generator in writing order (the count of tags before the tags).
  b.key('{', "active")
  b.add(if g.next() mod 2 == 0: "true" else: "false")
  b.key(',', "big")
  b.add($(int64(g.next() mod 1000000007'u64) * 1000))
  b.key(',', "id")
  b.add($i)
  b.key(',', "name")
  b.putStr("user-" & $(g.next() mod 1000000'u64))
  b.key(',', "nested")
  b.key('{', "depth")
  b.key('{', "value")
  b.add($(i mod 1000))
  b.add "}}"
  b.key(',', "note")
  b.putStr(if i mod 16 == 0: "line\n\"quoted\"\\end" else: "note " & $i)
  b.key(',', "scores")
  b.add '['
  for k in 0 ..< 4:
    if k > 0: b.add ','
    # $ of a float64: the shortest text that reads back the same double, without exponent here.
    b.add($(float64(2'u64 * (g.next() mod 200000'u64) + 1'u64) / 4.0))
  b.add ']'
  b.key(',', "tags")
  b.add '['
  let count = int(g.next() mod 4'u64)
  for k in 0 ..< count:
    if k > 0: b.add ','
    b.putStr("t" & $(g.next() mod 50'u64))
  b.add "]}"

proc document(n: int): string =
  var g = Gen(state: 42)
  result.key('{', "count")
  result.add($n)
  result.key(',', "records")
  result.add '['
  for i in 0 ..< n:
    if i > 0: result.add ','
    result.record(g, i)
  result.add "]}"

# ---- The tree and its parser ----

type
  Kind = enum
    kObject, kArray, kString, kInteger, kReal, kTrue, kFalse, kNull
  Member = object
    key: string
    value: Node
  Node {.acyclic.} = ref object  # a node, allocated one by one; a tree has no cycle
    case kind: Kind
    of kObject: members: seq[Member]  # in text order, no hash table
    of kArray: elems: seq[Node]
    of kString: bytes: string         # decoded UTF-8, in a buffer of the raw length
    of kInteger: integer: int64
    of kReal: real: float64
    of kTrue, kFalse, kNull: discard

proc fail(i: int) {.noreturn.} =
  quit("invalid JSON at byte " & $i)

template byteAt(s: string, i: int): char =
  ## The byte at i, '\0' past the end.
  (if i < s.len: s[i] else: '\0')

proc ws(s: string, i: var int) =
  while byteAt(s, i) in {' ', '\t', '\n', '\r'}: inc i

proc expect(s: string, i: var int, c: char) =
  if byteAt(s, i) != c: fail(i)
  inc i

proc hex4(s: string, i: var int): int =
  for _ in 0 ..< 4:
    let c = byteAt(s, i)
    var d = 0
    case c
    of '0' .. '9': d = ord(c) - ord('0')
    of 'a' .. 'f': d = ord(c) - ord('a') + 10
    of 'A' .. 'F': d = ord(c) - ord('A') + 10
    else: fail(i)
    result = result shl 4 or d
    inc i

proc parseString(s: string, i: var int): string =
  ## The string at the current quote, decoded into a buffer of its raw length (the decoded text
  ## is never longer); ends after the closing quote.
  expect(s, i, '"')
  var e = i
  while true:
    if e >= s.len: fail(e)  # the end of the text
    case s[e]
    of '"': break
    of '\\': e += 2
    of '\0' .. '\x1F': fail(e)  # a control character
    else: inc e
  result = newStringOfCap(e - i)
  while i < e:
    let c = s[i]
    inc i
    if c != '\\':
      result.add c
      continue
    let esc = s[i]
    inc i
    case esc
    of '"', '\\', '/': result.add esc
    of 'b': result.add '\b'
    of 'f': result.add '\f'
    of 'n': result.add '\n'
    of 'r': result.add '\r'
    of 't': result.add '\t'
    of 'u':
      var cp = hex4(s, i)
      if cp >= 0xD800 and cp < 0xDC00 and byteAt(s, i) == '\\' and byteAt(s, i + 1) == 'u':
        let at = i
        i += 2
        let second = hex4(s, i)
        if second >= 0xDC00 and second < 0xE000:
          cp = 0x10000 + ((cp - 0xD800) shl 10) + (second - 0xDC00)
        else:
          i = at  # not a pair: that escape is read on its own
      if cp >= 0xD800 and cp < 0xE000: fail(i)  # a lone surrogate
      result.add Rune(cp)  # in UTF-8
    else: fail(i - 1)
  inc i  # the closing quote

proc digits(s: string, i: var int) =
  ## One digit or more.
  if byteAt(s, i) notin {'0' .. '9'}: fail(i)
  while byteAt(s, i) in {'0' .. '9'}: inc i

const
  minDiv10 = low(int64) div 10        # low(int64) = 10 * minDiv10 - lastDigit
  lastDigit = -(low(int64) mod 10)    # 8

proc parseNumber(s: string, i: var int): Node =
  ## -?(0|[1-9][0-9]*)(.[0-9]+)?([eE][+-]?[0-9]+)? : without '.', 'e' or 'E', an int64
  ## accumulated digit by digit; else a real, converted by the standard library.
  let start = i
  let negative = byteAt(s, i) == '-'
  if negative: inc i
  var v = 0'i64  # built negative, so that low(int64) fits
  var overflow = false
  case byteAt(s, i)
  of '0': inc i
  of '1' .. '9':
    while byteAt(s, i) in {'0' .. '9'}:
      let d = int64(ord(s[i]) - ord('0'))
      if v < minDiv10 or (v == minDiv10 and d > lastDigit):
        overflow = true  # an error only if the number is an integer
      else:
        v = v * 10 - d
      inc i
  else: fail(i)
  var isReal = false
  if byteAt(s, i) == '.':
    isReal = true
    inc i
    digits(s, i)
  if byteAt(s, i) in {'e', 'E'}:
    isReal = true
    inc i
    if byteAt(s, i) in {'+', '-'}: inc i
    digits(s, i)
  if isReal:
    var x = 0.0
    if parseFloat(s, x, start) != i - start: fail(start)
    return Node(kind: kReal, real: x)
  if overflow or (not negative and v == low(int64)): fail(i)  # beyond int64
  result = Node(kind: kInteger, integer: (if negative: v else: -v))

proc parseLiteral(s: string, i: var int, word: string, kind: Kind): Node =
  if not s.continuesWith(word, i): fail(i)
  i += word.len
  result = Node(kind: kind)

proc parseValue(s: string, i: var int): Node

proc parseObject(s: string, i: var int): Node =
  expect(s, i, '{')
  result = Node(kind: kObject)
  ws(s, i)
  if byteAt(s, i) == '}':
    inc i
    return
  while true:
    ws(s, i)
    let key = parseString(s, i)
    ws(s, i)
    expect(s, i, ':')
    result.members.add Member(key: key, value: parseValue(s, i))
    ws(s, i)
    case byteAt(s, i)
    of ',': inc i
    of '}':
      inc i
      return
    else: fail(i)

proc parseArray(s: string, i: var int): Node =
  expect(s, i, '[')
  result = Node(kind: kArray)
  ws(s, i)
  if byteAt(s, i) == ']':
    inc i
    return
  while true:
    result.elems.add parseValue(s, i)
    ws(s, i)
    case byteAt(s, i)
    of ',': inc i
    of ']':
      inc i
      return
    else: fail(i)

proc parseValue(s: string, i: var int): Node =
  ws(s, i)
  case byteAt(s, i)
  of '{': result = parseObject(s, i)
  of '[': result = parseArray(s, i)
  of '"': result = Node(kind: kString, bytes: parseString(s, i))
  of 't': result = parseLiteral(s, i, "true", kTrue)
  of 'f': result = parseLiteral(s, i, "false", kFalse)
  of 'n': result = parseLiteral(s, i, "null", kNull)
  of '-', '0' .. '9': result = parseNumber(s, i)
  else: fail(i)

proc parse(text: string): Node =
  var i = 0
  result = parseValue(text, i)
  ws(text, i)
  if i != text.len: fail(i)

# ---- The walk ----

type Counters = object
  objects, arrays, strings, stringBytes, trues: int
  integers, quarters: int64

proc visit(c: var Counters, n: Node) {.gcsafe.} =
  ## The single's walk.
  case n.kind
  of kObject:
    inc c.objects
    for m in n.members:
      c.stringBytes += m.key.len
      c.visit(m.value)
  of kArray:
    inc c.arrays
    for e in n.elems:
      c.visit(e)
  of kString:
    inc c.strings
    c.stringBytes += n.bytes.len
  of kInteger:
    c.integers += n.integer
  of kReal:
    c.quarters += int64(n.real * 4.0)  # the conversion truncates toward zero
  of kTrue:
    inc c.trues
  of kFalse, kNull:
    discard

proc add(c: var Counters, d: Counters) =
  c.objects += d.objects
  c.arrays += d.arrays
  c.strings += d.strings
  c.stringBytes += d.stringBytes
  c.trues += d.trues
  c.integers += d.integers
  c.quarters += d.quarters

const parMin = 256  # the smallest array whose elements are walked by several threads

# A block of contiguous elements, walked by its own thread. The thread reads the nodes through
# this pointer and never copies a ref: no reference count changes under it. A ptr seq, not a
# ptr UncheckedArray: indexing keeps its bounds checks (SPEC.md §5.4).
type Chunk = object
  elems: ptr seq[Node]
  lo, count: int
  c: Counters

proc walkChunk(b: ptr Chunk) {.thread.} =
  var c: Counters  # on this thread's stack: no false sharing with the other blocks
  for k in b.lo ..< b.lo + b.count:
    c.visit(b.elems[][k])
  b.c = c

proc walk(c: var Counters, n: Node, t: int) =
  ## The single's walk; with t > 1, the elements of a large array are split into t contiguous
  ## blocks, each walked by its own thread (sums: the same in any order).
  case n.kind
  of kObject:
    inc c.objects
    for m in n.members:
      c.stringBytes += m.key.len
      c.walk(m.value, t)
  of kArray:
    inc c.arrays
    let total = n.elems.len
    if t > 1 and total >= parMin:
      let size = (total + t - 1) div t
      let count = (total + size - 1) div size
      var chunks = newSeq[Chunk](count)
      var threads = newSeq[Thread[ptr Chunk]](count)
      for k in 0 ..< count:
        let lo = k * size
        chunks[k] = Chunk(elems: addr n.elems, lo: lo, count: min(size, total - lo))
        createThread(threads[k], walkChunk, addr chunks[k])
      joinThreads(threads)
      for b in chunks:
        c.add b.c
    else:
      for e in n.elems:
        c.walk(e, t)
  else:
    c.visit(n)

proc threadCount(): int =
  ## BENCH_CPU when it holds a positive number, else the processors available.
  try:
    result = parseInt(getEnv("BENCH_CPU"))
  except ValueError:
    result = 0
  if result <= 0: result = countProcessors()
  if result <= 0: result = 1

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 1000
  let t = threadCount()
  let text = document(n)
  var c: Counters
  for _ in 0 ..< 10:
    let tree = parse(text)
    c.walk(tree, t)
    # the tree is freed here, at the end of its scope, by this thread
  echo "bytes=", 10 * text.len, " objects=", c.objects, " arrays=", c.arrays, " strings=", c.strings,
    " stringBytes=", c.stringBytes, " trues=", c.trues, " integers=", c.integers,
    " quarters=", c.quarters

main()
