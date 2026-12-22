// Thread ring, Rust version: 503 tokio tasks linked by bounded channels (capacity 1) pass a token n times;
// the task that receives 0 is written.
use tokio::sync::{mpsc, oneshot};

const RING: usize = 503;

#[tokio::main]
async fn main() {
    let n: u32 = std::env::args().nth(1).map(|s| s.parse().unwrap()).unwrap_or(5000000);
    let mut senders = Vec::with_capacity(RING);
    let mut receivers = Vec::with_capacity(RING);
    for _ in 0..RING {
        let (tx, rx) = mpsc::channel::<u32>(1);
        senders.push(tx);
        receivers.push(Some(rx));
    }
    let (done_tx, done_rx) = oneshot::channel::<usize>();
    let mut done_tx = Some(done_tx);
    let done = std::sync::Arc::new(std::sync::Mutex::new(done_tx.take()));
    for i in 0..RING {
        let mut rx = receivers[i].take().unwrap();
        let tx = senders[(i + 1) % RING].clone();
        let done = done.clone();
        tokio::spawn(async move {
            while let Some(token) = rx.recv().await {
                if token == 0 {
                    if let Some(d) = done.lock().unwrap().take() {
                        let _ = d.send(i + 1);
                    }
                    return;
                }
                match tx.try_send(token - 1) {
                    Ok(()) => {},
                    Err(mpsc::error::TrySendError::Closed(_)) => return,
                    Err(mpsc::error::TrySendError::Full(token)) => {
                        if tx.send(token).await.is_err() {
                            return;
                        }
                    }
                }
            }
        });
    }
    senders[0].send(n).await.unwrap();
    println!("{}", done_rx.await.unwrap());
    std::process::exit(0);
}
