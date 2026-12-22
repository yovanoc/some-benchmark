// Thread ring, Rust version: Rust has no standard lightweight tasks, so one std::thread per task.
// 503 threads linked by std::sync::mpsc::sync_channel(1) (capacity 1) pass a token n times; the
// thread that receives 0 is written.
use std::sync::mpsc::{sync_channel, Receiver, SyncSender};
use std::thread;

const RING: usize = 503;

fn main() {
    let n: u32 = std::env::args().nth(1).map(|s| s.parse().unwrap()).unwrap_or(5000000);
    let (senders, receivers): (Vec<SyncSender<u32>>, Vec<Receiver<u32>>) = (0..RING).map(|_| sync_channel(1)).unzip();
    let (done_tx, done_rx) = sync_channel::<usize>(1);
    for (i, rx) in receivers.into_iter().enumerate() {
        let tx = senders[(i + 1) % RING].clone();
        let done = done_tx.clone();
        thread::spawn(move || loop {
            let token = rx.recv().unwrap();
            if token == 0 {
                done.send(i + 1).unwrap();
                return;
            }
            tx.send(token - 1).unwrap();
        });
    }
    senders[0].send(n).unwrap();
    println!("{}", done_rx.recv().unwrap());
    std::process::exit(0); // the other threads stay blocked on their channel
}
