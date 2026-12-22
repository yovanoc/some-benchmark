# jsonparse, optimized table (see SPEC.md, section 5.4): the single-thread algorithm (single/README.md), with
# the 10 parse-and-walk rounds taken one by one from an atomic counter by BENCH_CPU threads
# (std/typedthreads, at most 10); each round parses its own tree (`ref object` per node), walks it
# and drops it; the totals of round 9 are printed.
# Non vérifié : écrit sans toolchain Nim.
import std/[atomics, cpuinfo, os, strutils, typedthreads, unicode]

# ---- Writing the document ----

type Gen = object
  state: uint64

proc next(g: var Gen): uint64 =
  g.state = g.state * 6364136223846793005'u64 + 1442695040888963407'u64
  g.state shr 33

# A JSON string: quotes, \" \\ and control characters escaped.
proc putStr(b: var string, s: string) =
  b.add '"'
  for c in s:
    case c
    of '"': b.add "\\\""
    of '\\': b.add "\\\\"
    of '\n': b.add "\\n"
    of '\r': b.add "\\r"
    of '\t': b.add "\\t"
    of '\0' .. '\x08', '\x0B', '\x0C', '\x0E' .. '\x1F': b.add "\\u" & toLowerAscii(toHex(ord(c), 4))
    else: b.add c
  b.add '"'

proc record(b: var string, g: var Gen, i: uint64) =
  b.add "{\"active\":"
  b.add(if g.next() mod 2 == 0: "true" else: "false")
  b.add ",\"big\":"
  b.add $(int64(g.next() mod 1000000007'u64) * 1000)
  b.add ",\"id\":"
  b.add $i
  b.add ",\"name\":"
  b.putStr("user-" & $(g.next() mod 1000000))
  b.add ",\"nested\":{\"depth\":{\"value\":"
  b.add $(i mod 1000)
  b.add "}},\"note\":"
  b.putStr(if i mod 16 == 0: "line\n\"quoted\"\\end" else: "note " & $i)
  b.add ",\"scores\":["
  for k in 0 ..< 4:
    if k > 0: b.add ','
    # $ of a float: the shortest form, here an exact quarter without trailing zeros.
    b.add $(float64(2 * (g.next() mod 200000) + 1) / 4.0)
  b.add "],\"tags\":["
  let count = g.next() mod 4
  for k in 0'u64 ..< count:
    if k > 0: b.add ','
    b.putStr("t" & $(g.next() mod 50))
  b.add "]}"

proc build(n: uint64): string =
  var g = Gen(state: 42)
  result = "{\"count\":" & $n & ",\"records\":["
  for i in 0'u64 ..< n:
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
  Node = ref object
    case kind: Kind
    of kObject: members: seq[Member]  # in text order
    of kArray: items: seq[Node]
    of kString: bytes: string         # decoded UTF-8
    of kInteger: integer: int64
    of kReal: real: float64
    of kTrue, kFalse, kNull: discard

proc fail(i: int) {.noreturn.} =
  raise newException(ValueError, "invalid JSON at byte " & $i)

template peek(s: string, i: int): char =
  (if i < s.len: s[i] else: '\0')

proc ws(s: string, i: var int) =
  while peek(s, i) in {' ', '\t', '\n', '\r'}: inc i

proc expect(s: string, i: var int, c: char) =
  if peek(s, i) != c: fail(i)
  inc i

proc hex4(s: string, i: var int): int =
  if i + 4 > s.len: fail(i)
  for k in 0 ..< 4:
    let c = s[i]
    var d: int
    case c
    of '0' .. '9': d = ord(c) - ord('0')
    of 'a' .. 'f': d = ord(c) - ord('a') + 10
    of 'A' .. 'F': d = ord(c) - ord('A') + 10
    else: fail(i)
    result = result shl 4 or d
    inc i

# Decodes the string after its opening quote into a new buffer; ends after the closing quote.
proc str(s: string, i: var int): string =
  var e = i
  while true:
    if e >= s.len: fail(e)
    if s[e] == '"': break
    e += (if s[e] == '\\': 2 else: 1)
  result = newStringOfCap(e - i)  # decoded never longer than raw
  while s[i] != '"':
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
      if cp >= 0xD800 and cp < 0xDC00 and i + 1 < s.len and s[i] == '\\' and s[i + 1] == 'u':
        let save = i
        i += 2
        let lo = hex4(s, i)
        if lo >= 0xDC00 and lo < 0xE000: cp = 0x10000 + ((cp - 0xD800) shl 10) + (lo - 0xDC00)
        else: i = save
      if cp >= 0xD800 and cp < 0xE000: cp = 0xFFFD  # lone surrogate
      result.add toUTF8(Rune(cp))
    else: fail(i)
  inc i

proc literal(s: string, i: var int, word: string, kind: Kind): Node =
  if not s.continuesWith(word, i): fail(i)
  i += word.len
  Node(kind: kind)

proc value(s: string, i: var int): Node =
  ws(s, i)
  case peek(s, i)
  of '{':
    inc i
    result = Node(kind: kObject)
    ws(s, i)
    if peek(s, i) == '}':
      inc i
      return
    while true:
      ws(s, i)
      expect(s, i, '"')
      let key = str(s, i)
      ws(s, i)
      expect(s, i, ':')
      result.members.add Member(key: key, value: value(s, i))
      ws(s, i)
      if peek(s, i) == ',':
        inc i
        continue
      expect(s, i, '}')
      return
  of '[':
    inc i
    result = Node(kind: kArray)
    ws(s, i)
    if peek(s, i) == ']':
      inc i
      return
    while true:
      result.items.add value(s, i)
      ws(s, i)
      if peek(s, i) == ',':
        inc i
        continue
      expect(s, i, ']')
      return
  of '"':
    inc i
    result = Node(kind: kString, bytes: str(s, i))
  of 't': result = literal(s, i, "true", kTrue)
  of 'f': result = literal(s, i, "false", kFalse)
  of 'n': result = literal(s, i, "null", kNull)
  else:
    let start = i
    let neg = peek(s, i) == '-'
    if neg: inc i
    if peek(s, i) notin Digits: fail(i)
    var v = 0'u64  # shortcut: no overflow check, the document stays far below 2^63
    while peek(s, i) in Digits:
      v = v * 10 + uint64(ord(s[i]) - ord('0'))
      inc i
    if peek(s, i) in {'.', 'e', 'E'}:
      while peek(s, i) in {'0' .. '9', '.', 'e', 'E', '+', '-'}: inc i
      result = Node(kind: kReal, real: parseFloat(s[start ..< i]))  # raises ValueError if invalid
    else:
      result = Node(kind: kInteger, integer: (if neg: -cast[int64](v) else: cast[int64](v)))

proc parse(text: string): Node =
  var i = 0
  result = value(text, i)
  ws(text, i)
  if i != text.len: fail(i)

# ---- The walk ----

type Walk = object
  objects, arrays, strings, stringBytes, trues: uint64
  integers, quarters: int64

proc visit(w: var Walk, n: Node) =
  case n.kind
  of kObject:
    inc w.objects
    for m in n.members:
      w.stringBytes += uint64(m.key.len)
      w.visit(m.value)
  of kArray:
    inc w.arrays
    for e in n.items:
      w.visit(e)
  of kString:
    inc w.strings
    w.stringBytes += uint64(n.bytes.len)
  of kInteger:
    w.integers += n.integer
  of kReal:
    w.quarters += int64(n.real * 4.0)
  of kTrue:
    inc w.trues
  of kFalse, kNull:
    discard

const rounds = 10

type Job = object
  text: ptr string
  next: ptr Atomic[int]
  walks: ptr array[rounds, Walk]

proc worker(job: Job) {.thread.} =
  while true:
    let round = job.next[].fetchAdd(1, moRelaxed)
    if round >= rounds: break
    let tree = parse(job.text[])
    var w: Walk
    w.visit(tree)
    job.walks[][round] = w

proc threads(): int =
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = countProcessors()

proc main() =
  let n = if paramCount() > 0: uint64(parseBiggestUInt(paramStr(1))) else: 1000'u64
  var text = build(n)
  var next: Atomic[int]
  next.store(0)
  var walks: array[rounds, Walk]
  var running = newSeq[Thread[Job]](min(threads(), rounds))
  for t in running.mitems:
    createThread(t, worker, Job(text: addr text, next: addr next, walks: addr walks))
  joinThreads(running)
  let last = walks[rounds - 1]
  echo "bytes=", text.len, " objects=", last.objects, " arrays=", last.arrays, " strings=", last.strings,
    " stringBytes=", last.stringBytes, " trues=", last.trues, " integers=", last.integers,
    " quarters=", last.quarters

main()
