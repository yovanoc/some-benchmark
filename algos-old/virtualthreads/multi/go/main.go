// Virtual threads benchmark, Go version: goroutines.
// n goroutines each yield 10 times, sleep 1 ms, then add their index to a sum; main waits for all.
package main

import (
	"fmt"
	"os"
	"runtime"
	"strconv"
	"sync"
	"sync/atomic"
	"time"
)

func main() {
	n := 100000
	if len(os.Args) > 1 {
		n, _ = strconv.Atoi(os.Args[1])
	}
	var sum int64
	var wg sync.WaitGroup
	wg.Add(n)
	for i := 0; i < n; i++ {
		go func(i int64) {
			for k := 0; k < 10; k++ {
				runtime.Gosched()
			}
			time.Sleep(time.Millisecond)
			atomic.AddInt64(&sum, i)
			wg.Done()
		}(int64(i))
	}
	wg.Wait()
	fmt.Printf("virtual threads: %d, sum: %d\n", n, sum)
}
