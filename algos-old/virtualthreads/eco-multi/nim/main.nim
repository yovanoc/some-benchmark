# Virtual threads benchmark, Nim version: std/asyncdispatch tasks (one event loop on one thread,
# the standard library's lightweight tasks).
# n tasks each yield 10 times, sleep 1 ms, then add their index to a sum; main waits for all.
import std/[asyncdispatch, os, strutils]

var sum: int64 = 0

proc yieldNow(): Future[void] =
  ## Suspends the calling task and queues it behind the other ready tasks of the dispatcher.
  let future = newFuture[void]("yieldNow")
  callSoon(proc () = future.complete())
  future

proc worker(index: int64) {.async.} =
  for k in 0 ..< 10:
    await yieldNow()
  await sleepAsync(1)
  sum += index

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 100000
  # callSoon only defers once the dispatcher exists.
  discard getGlobalDispatcher()
  var tasks = newSeqOfCap[Future[void]](n)
  for i in 0 ..< n:
    tasks.add worker(int64(i))
  waitFor all(tasks)
  echo "virtual threads: ", n, ", sum: ", sum

main()
