// threadring, eco-multi table (SPEC.md, annex A.14), ecosystem: SPEC.md §6.4 names no light-task
// library for Go, so its standard goroutines and channels do the work (level 1). 503 goroutines,
// numbered 1 to 503, linked in a ring by 503 channels of capacity 1. Goroutine i reads channel i
// and writes token - 1 into channel i + 1, the last one into the first channel; the goroutine that
// reads 0 signals its number on a channel of capacity 1 and ends. main writes n into the first
// channel and prints the signaled number. Default runtime: GOMAXPROCS comes from the environment
// (BENCH_CPU=1: one processor), the program does not read BENCH_CPU.
package main

import (
	"fmt"
	"os"
	"strconv"
)

const ring = 503

// task is goroutine id of the ring: it passes the token on, minus one, until it reads 0.
func task(id int, input <-chan int, output, done chan<- int) {
	for {
		token := <-input
		if token == 0 {
			done <- id
			return
		}
		output <- token - 1
	}
}

func main() {
	n := 5000000
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			panic(err)
		}
	}
	channels := make([]chan int, ring)
	for i := range channels {
		channels[i] = make(chan int, 1)
	}
	done := make(chan int, 1)
	for i := range ring {
		go task(i+1, channels[i], channels[(i+1)%ring], done)
	}
	channels[0] <- n
	fmt.Println(<-done)
}
