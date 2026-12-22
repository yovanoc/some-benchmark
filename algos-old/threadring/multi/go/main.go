// Thread ring, Go version: 503 goroutines linked by buffered channels (capacity 1) pass a token n times;
// the goroutine that receives 0 is written.
package main

import (
	"fmt"
	"os"
	"strconv"
)

const ring = 503

func main() {
	n := 5000000
	if len(os.Args) > 1 {
		n, _ = strconv.Atoi(os.Args[1])
	}
	chans := make([]chan int, ring)
	for i := range chans {
		chans[i] = make(chan int, 1)
	}
	done := make(chan int)
	for i := 0; i < ring; i++ {
		go func(id int, in, out chan int) {
			for {
				t := <-in
				if t == 0 {
					done <- id
					return
				}
				out <- t - 1
			}
		}(i+1, chans[i], chans[(i+1)%ring])
	}
	chans[0] <- n
	fmt.Println(<-done)
}
