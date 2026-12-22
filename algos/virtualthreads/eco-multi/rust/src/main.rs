//! virtualthreads, écosystème eco-multi (SPEC.md, annexe A.15), with tokio: main spawns n tasks
//! (tokio::spawn), all alive together; task i waits until a closed latch opens, a tokio::sync::watch
//! channel awaited with wait_for, then adds i to a shared atomic sum. Once the n tasks are spawned,
//! main opens the latch with send(true), awaits each JoinHandle in order and prints the sum.
//! Default tokio runtime (#[tokio::main]): the runtime takes its worker count from the environment
//! (TOKIO_WORKER_THREADS), the program does not read BENCH_CPU.
use std::sync::atomic::{AtomicU64, Ordering};
use tokio::sync::watch;

static SUM: AtomicU64 = AtomicU64::new(0);

#[tokio::main]
async fn main() {
    let n: u64 = std::env::args().nth(1).map_or(1_000_000, |s| s.parse().unwrap());
    let (latch, opened) = watch::channel(false);
    let handles: Vec<_> = (0..n)
        .map(|i| {
            let mut opened = opened.clone();
            tokio::spawn(async move {
                opened.wait_for(|&open| open).await.unwrap();
                SUM.fetch_add(i, Ordering::Relaxed);
            })
        })
        .collect();
    latch.send(true).unwrap();
    for handle in handles {
        handle.await.unwrap();
    }
    println!("virtual threads: {}, sum: {}", n, SUM.load(Ordering::Relaxed));
}
