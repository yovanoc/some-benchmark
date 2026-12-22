// binary-trees, optimized table (see SPEC.md, section 5.4): the single-thread algorithm, with the trees
// of every depth spread over BENCH_CPU std::threads (thread::scope) that take chunks from an
// atomic counter (dynamic chunks). Rust has no arena in its standard library: each node stays a
// Box of the default allocator.

use std::sync::atomic::{AtomicUsize, Ordering};
use std::thread;

struct Node {
    left: Option<Box<Node>>,
    right: Option<Box<Node>>,
}

fn make(depth: i32) -> Box<Node> {
    let mut n = Box::new(Node { left: None, right: None });
    if depth > 0 {
        n.left = Some(make(depth - 1));
        n.right = Some(make(depth - 1));
    }
    n
}

fn check(node: &Node) -> i64 {
    match (&node.left, &node.right) {
        (Some(l), Some(r)) => 1 + check(l) + check(r),
        _ => 1,
    }
}

fn threads() -> usize {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map(|p| p.get()).unwrap_or(1))
}

fn main() {
    let n: i32 = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(21);
    let nt = threads();
    let min_depth = 4;
    let max_depth = if n < min_depth + 2 { min_depth + 2 } else { n };
    let stretch = max_depth + 1;
    println!("stretch tree of depth {}\t check: {}", stretch, check(&make(stretch)));
    let long_lived = make(max_depth);
    let nd = ((max_depth - min_depth) / 2 + 1) as usize;
    let mut chunks = Vec::new();
    for k in 0..nd {
        let d = min_depth + 2 * k as i32;
        let it: i64 = 1 << (max_depth - d + min_depth);
        let cs = (it / (8 * nt as i64)).max(1);
        let mut done = 0;
        while done < it {
            chunks.push((k, cs.min(it - done)));
            done += cs;
        }
    }
    let next = AtomicUsize::new(0);
    let mut checks = vec![0i64; nd];
    thread::scope(|scope| {
        let running: Vec<_> = (0..nt)
            .map(|_| {
                let (chunks, next) = (&chunks, &next);
                scope.spawn(move || {
                    let mut local = vec![0i64; nd];
                    loop {
                        let i = next.fetch_add(1, Ordering::Relaxed);
                        let Some(&(k, count)) = chunks.get(i) else { break };
                        let d = min_depth + 2 * k as i32;
                        for _ in 0..count {
                            local[k] += check(&make(d));
                        }
                    }
                    local
                })
            })
            .collect();
        for h in running {
            for (c, x) in checks.iter_mut().zip(h.join().unwrap()) {
                *c += x;
            }
        }
    });
    for (k, c) in checks.iter().enumerate() {
        let d = min_depth + 2 * k as i32;
        println!("{}\t trees of depth {}\t check: {}", 1i64 << (max_depth - d + min_depth), d, c);
    }
    println!("long lived tree of depth {}\t check: {}", max_depth, check(&long_lived));
}
