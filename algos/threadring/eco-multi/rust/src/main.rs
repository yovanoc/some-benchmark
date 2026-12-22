//! threadring, écosystème eco-multi (SPEC.md, annexe A.14), with tokio: 503 tasks, numbered 1 to
//! 503, linked in a ring by 503 tokio mpsc channels of capacity 1. Task i reads channel i and writes
//! token - 1 into channel i + 1, the last task into the first channel; the task that reads 0 signals
//! its number and ends. main writes n into the first channel and prints the signaled number.
//! Default tokio runtime (#[tokio::main]): the runtime takes its worker count from the environment
//! (TOKIO_WORKER_THREADS), the program does not read BENCH_CPU.
use tokio::sync::mpsc;

const RING: usize = 503;

#[tokio::main]
async fn main() {
    let n: u32 = std::env::args().nth(1).map_or(5_000_000, |s| s.parse().unwrap());
    let (senders, receivers): (Vec<_>, Vec<_>) = (0..RING).map(|_| mpsc::channel::<u32>(1)).unzip();
    let (done, mut signaled) = mpsc::channel::<usize>(1);
    for (i, mut input) in receivers.into_iter().enumerate() {
        let output = senders[(i + 1) % RING].clone();
        let done = done.clone();
        tokio::spawn(async move {
            // recv returns None only when main's senders are dropped, at the end of the program.
            while let Some(token) = input.recv().await {
                if token == 0 {
                    done.send(i + 1).await.unwrap();
                    return;
                }
                output.send(token - 1).await.unwrap();
            }
        });
    }
    senders[0].send(n).await.unwrap();
    println!("{}", signaled.recv().await.unwrap());
}
