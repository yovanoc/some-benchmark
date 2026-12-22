# Thread ring, Nim version: 503 std/asyncdispatch tasks (one event loop on one thread) linked by
# one-item awaitable channels pass a token n times; the task that receives 0 is written.
#
# Adapted from the concurrent prime sieve of Programming-Language-Benchmarks:
# https://github.com/hanabi1224/Programming-Language-Benchmarks/blob/main/bench/algorithm/coro-prime-sieve/3.nim
# MIT License, Copyright (c) 2021 hanabi1224.
# Kept: the Channel type with newChannel, send and recv, and tasks started with asyncCheck.
# Changed: the pipeline of filters is a ring of 503 links, the winner completes a future, and the
# dispatcher is created before the first send.
import std/[asyncdispatch, os, strutils]

const Ring = 503

##
## # Channel[T]
##
## Nim's asyncdispatch has no awaitable channel type; this is a very simple one-item one.
##

type Channel[T] = object
  ## An simple one-item, async-awaitable Channel.
  untilIsEmpty: Future[void]
  untilIsFull: Future[void]
  val: T

proc newChannel[T](): ref Channel[T] =
  ## Initializer. Allocate a new ref Channel object on the heap.
  result = new Channel[T]
  result[].untilIsEmpty = newFuture[void]()
  result[].untilIsFull = newFuture[void]()
  result[].untilIsEmpty.complete()

proc send[T](chan: ref Channel[T], val: T) {.async.} =
  # Accept val if empty, otherwise, suspend until empty.
  await chan[].untilIsEmpty
  chan[].untilIsEmpty = newFuture[void]()
  chan[].val = val
  chan[].untilIsFull.complete()

proc recv[T](chan: ref Channel[T]): Future[T] {.async.} =
  # Return held val if full, otherwise, suspend until full.
  await chan[].untilIsFull
  chan[].untilIsFull = newFuture[void]()
  result = chan[].val
  chan[].untilIsEmpty.complete()

##
## # Benchmark
##

proc link(id: int, inChan, outChan: ref Channel[int], done: Future[int]) {.async.} =
  ## Passes the token of `inChan`, decremented, to `outChan`; completes `done` on receiving 0.
  while true:
    let token = await inChan.recv()
    if token == 0:
      done.complete(id)
      return
    await outChan.send(token - 1)

proc main(n: int) {.async.} =
  var channels = newSeq[ref Channel[int]](Ring)
  for i in 0 ..< Ring:
    channels[i] = newChannel[int]()
  let done = newFuture[int]("done")
  # The ring is abandoned once the winner is known.
  for i in 0 ..< Ring:
    asyncCheck link(i + 1, channels[i], channels[(i + 1) mod Ring], done)
  await channels[0].send(n)
  echo await done

when isMainModule:

  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 5000000
  # Futures only defer their callbacks once the dispatcher exists: without it the hops would recurse.
  discard getGlobalDispatcher()
  waitFor main(n)
