// virtualthreads, eco-multi table (SPEC.md, annex A.15). Go's light tasks are in its standard
// library (§6.4 names no library for Go: level 1), and A.15 fixes the calls of each language, so
// this is the program of the multi table (multi/go): main starts n goroutines (go task(i)), all
// alive together; goroutine i waits until a closed latch opens, a receive on a channel that main
// closes with close, then adds i to a shared atomic sum. Once the n goroutines are started, main
// closes the channel, waits for the n goroutines with a sync.WaitGroup and prints the sum. Default
// runtime: the scheduler takes its number of threads from GOMAXPROCS, set by the bench from
// BENCH_CPU; the program does not read BENCH_CPU.
package main

import (
	"fmt"
	"os"
	"strconv"
	"sync"
	"sync/atomic"
)

var (
	latch = make(chan struct{})
	sum   atomic.Int64
	wg    sync.WaitGroup
)

func task(i int) {
	<-latch
	sum.Add(int64(i))
	wg.Done()
}

func main() {
	n := 1000000
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			panic(err)
		}
	}
	wg.Add(n)
	for i := range n {
		go task(i)
	}
	close(latch)
	wg.Wait()
	fmt.Printf("virtual threads: %d, sum: %d\n", n, sum.Load())
}
