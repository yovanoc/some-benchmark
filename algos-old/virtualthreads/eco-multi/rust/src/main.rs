// Virtual threads benchmark, Rust version: tokio tasks on the multi-threaded runtime.
// n tasks each yield 10 times, sleep 1 ms, then add their index to a sum; main awaits them all.
use std::sync::atomic::{AtomicI64, Ordering};
use std::sync::Arc;
use std::time::Duration;

#[tokio::main]
async fn main() {
    let n: i64 = std::env::args().nth(1).map(|s| s.parse().unwrap()).unwrap_or(100000);
    let sum = Arc::new(AtomicI64::new(0));
    let mut handles = Vec::with_capacity(n as usize);
    for i in 0..n {
        let sum = sum.clone();
        handles.push(tokio::spawn(async move {
            for _ in 0..10 {
                tokio::task::yield_now().await;
            }
            tokio::time::sleep(Duration::from_millis(1)).await;
            sum.fetch_add(i, Ordering::Relaxed);
        }));
    }
    for h in handles {
        h.await.unwrap();
    }
    println!("virtual threads: {}, sum: {}", n, sum.load(Ordering::Relaxed));
}
