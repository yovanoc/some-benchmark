# jsonserialize, table opt (SPEC.md §5.4 and annex A.6), Nim, no library. The single's algorithm,
# one round after the other: 10 times, builds the document of n records (generator from state 42)
# as a tree of `ref object` nodes allocated one by one (the default memory management, ORC;
# objects: seq of (key, node) pairs in insertion order, arrays: seq of nodes, every seq born
# empty), writes it with the hand-written recursive serializer into a string born empty (strings
# escaped by hand, numbers through `$`), then drops the tree. Prints the bytes of the 10 texts and
# the CRC-32 (IEEE, hand-written on a 256-entry table) of the last one.
# Features of §5.4. Family 1, inside each round, with BENCH_CPU threads of std/typedthreads and
# contiguous blocks of records: the generator runs on the main thread, in order, and keeps its
# draws (as fasta's multi does). Each thread builds one block of records from them; the main
# thread puts them in order in the records array of the tree; the same thread then writes its
# block into its own string, appended in order to the text, and at last frees its block. The
# threads and the main thread take turns through the Channels of the standard library. Nim's
# allocator has one heap per thread: a node freed by the thread that allocated it goes back to its
# heap directly, where a node freed by any other thread takes the slow path between heaps (the
# earlier opt, which built, wrote and freed with three sets of threads, took 1.29 × the single's
# time on the bench machine, JOURNAL.md). The threads reach the tree through pointers only, and no
# two threads touch a node at the same time. Family 7: the node type is {.acyclic.} (a tree has no
# cycle), so ORC never takes a node as a cycle candidate.
import std/[cpuinfo, os, strutils, typedthreads]

type
  Kind = enum
    kBool, kInt, kFloat, kString, kArray, kObject

  # A node, allocated one by one.
  Node {.acyclic.} = ref object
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

  # The draws of a block of records, taken in order.
  Draws = object
    d: ptr seq[uint32]
    k: int

  # A thread and its block of records first ..< last, whose draws start at draws[start].
  Worker = object
    draws: ptr seq[uint32]
    start: int
    first, last: int
    part: seq[Node]        # its records, made by its thread
    records: ptr seq[Node] # the records array of the tree, filled by the main thread
    text: string           # its records written
    go: Channel[int]       # from the main thread: write, then free
    done: ptr Channel[int] # to the main thread: built, written, freed

proc lo(j, t, len: int): int =
  # Block j of the t contiguous blocks of 0 ..< len: lo(j) ..< lo(j + 1).
  j * len div t

proc next(g: var Gen): uint64 =
  g.state = g.state * 6364136223846793005'u64 + 1442695040888963407'u64
  g.state shr 33

proc drawRecord(g: var Gen, output: var seq[uint32]) =
  # The draws of one record, in writing order: active, big, name and the 4 scores, the count of
  # tags, then the tags. r < 2^31 fits in a uint32.
  for k in 0 ..< 7:
    output.add(uint32(g.next()))
  let count = g.next()
  output.add(uint32(count))
  for k in 0 ..< int(count mod 4):
    output.add(uint32(g.next()))

proc next(src: var Draws): uint64 =
  result = uint64(src.d[][src.k])
  inc src.k

proc record(src: var Draws, i: int): Node =
  # Record i, members in alphabetical order, as in the single.
  result = Node(kind: kObject)
  result.members.add(("active", Node(kind: kBool, b: src.next() mod 2 == 0)))
  result.members.add(("big", Node(kind: kInt, i: int64(src.next() mod 1000000007) * 1000)))
  result.members.add(("id", Node(kind: kInt, i: int64(i))))
  result.members.add(("name", Node(kind: kString, s: "user-" & $(src.next() mod 1000000))))
  let depth = Node(kind: kObject)
  depth.members.add(("value", Node(kind: kInt, i: int64(i mod 1000))))
  let nested = Node(kind: kObject)
  nested.members.add(("depth", depth))
  result.members.add(("nested", nested))
  let note = if i mod 16 == 0: "line\n\"quoted\"\\end" else: "note " & $i
  result.members.add(("note", Node(kind: kString, s: note)))
  let scores = Node(kind: kArray)
  for k in 0 ..< 4:
    scores.elems.add(Node(kind: kFloat, f: float64(2 * (src.next() mod 200000) + 1) / 4.0))
  result.members.add(("scores", scores))
  let count = int(src.next() mod 4)
  let tags = Node(kind: kArray)
  for k in 0 ..< count:
    tags.elems.add(Node(kind: kString, s: "t" & $(src.next() mod 50)))
  result.members.add(("tags", tags))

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
  # The single's serializer. `$` of a float: the shortest text that reads back the same double,
  # never an exponent here.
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

proc work(w: ptr Worker) {.thread.} =
  # Builds the block, writes it, frees it: every node of the block is allocated and freed here.
  var src = Draws(d: w.draws, k: w.start)
  for i in w.first ..< w.last:
    w.part.add(src.record(i))
  w.done[].send(0)
  discard w.go.recv()
  for k in w.first ..< w.last:
    if k > 0: w.text.add(',')
    w.text.serialize(w.records[][k])
  w.done[].send(0)
  discard w.go.recv()
  for k in w.first ..< w.last:
    w.records[][k] = nil
  w.part = @[] # the last references: frees the records
  w.text = ""
  w.done[].send(0)

proc wait(done: var Channel[int], t: int) =
  for j in 0 ..< t:
    discard done.recv()

proc writeDoc(output: var string, root: Node, workers: var seq[Worker], done: var Channel[int]) =
  # The single's serializer for the root object; its array, the records, is written by the
  # threads that made them, each into its own string, appended in order.
  output.add('{')
  for k in 0 ..< root.members.len:
    if k > 0: output.add(',')
    output.jsonString(root.members[k][0])
    output.add(':')
    let value = root.members[k][1]
    if value.kind == kArray:
      output.add('[')
      for w in workers.mitems: w.go.send(0)
      done.wait(workers.len)
      for w in workers: output.add(w.text)
      output.add(']')
    else:
      output.serialize(value)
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

proc round(n, t: int): string =
  # One round: the tree built, written into the returned text, then dropped.
  var g = Gen(state: 42)
  var draws: seq[uint32]
  var starts = newSeq[int](t) # the first draw of each block
  for j in 0 ..< t:
    starts[j] = draws.len
    for i in lo(j, t, n) ..< lo(j + 1, t, n):
      g.drawRecord(draws)
  var done: Channel[int]
  done.open()
  let records = Node(kind: kArray)
  var workers = newSeq[Worker](t)
  var threads = newSeq[Thread[ptr Worker]](t)
  for j in 0 ..< t:
    workers[j].draws = addr draws
    workers[j].start = starts[j]
    workers[j].first = lo(j, t, n)
    workers[j].last = lo(j + 1, t, n)
    workers[j].records = addr records.elems
    workers[j].done = addr done
    workers[j].go.open()
    createThread(threads[j], work, addr workers[j])
  done.wait(t)
  for j in 0 ..< t:
    for k in 0 ..< workers[j].part.len:
      records.elems.add(workers[j].part[k])
  let root = Node(kind: kObject)
  root.members.add(("count", Node(kind: kInt, i: int64(n))))
  root.members.add(("records", records))
  result.writeDoc(root, workers, done)
  for w in workers.mitems: w.go.send(0)
  joinThreads(threads)
  for w in workers.mitems: w.go.close()
  done.close()

proc threadCount(): int =
  # BENCH_CPU when it holds a positive number, else the processors available.
  result = try: parseInt(getEnv("BENCH_CPU")) except ValueError: 0
  if result <= 0: result = max(1, countProcessors())

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 1000
  let t = threadCount()
  var bytes = 0
  var last = ""
  for r in 0 ..< 10:
    var text = round(n, t)
    bytes += text.len
    last = move(text)
  echo "bytes=", bytes, " crc32=", crc32(last)

main()
