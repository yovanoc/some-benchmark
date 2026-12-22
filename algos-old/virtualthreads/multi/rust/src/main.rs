// Virtual threads benchmark, Rust version: Rust has no standard lightweight tasks, so one
// std::thread per task. n threads (detached: their JoinHandle is dropped) each yield 10 times
// (thread::yield_now), sleep 1 ms, then add their index to the sum; main waits on a Condvar until
// the counter of finished threads reaches n.
use std::sync::{Arc, Condvar, Mutex};
use std::thread;
use std::time::Duration;

fn main() {
    let n: u64 = std::env::args().nth(1).map(|s| s.parse().unwrap()).unwrap_or(100000);
    // (sum, finished threads)
    let state = Arc::new((Mutex::new((0u64, 0u64)), Condvar::new()));
    for i in 0..n {
        let state = state.clone();
        thread::spawn(move || {
            for _ in 0..10 {
                thread::yield_now();
            }
            thread::sleep(Duration::from_millis(1));
            let (lock, all_done) = &*state;
            let mut s = lock.lock().unwrap();
            s.0 += i;
            s.1 += 1;
            all_done.notify_one();
        });
    }
    let (lock, all_done) = &*state;
    let s = all_done.wait_while(lock.lock().unwrap(), |s| s.1 < n).unwrap();
    println!("virtual threads: {}, sum: {}", n, s.0);
}
