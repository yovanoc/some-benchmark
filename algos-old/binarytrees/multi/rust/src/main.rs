// binary-trees, multithreaded, the plain algorithm of the multi-thread table (see multi/README.md):
// the single-thread algorithm, the trees of each depth shared between BENCH_CPU std::threads
// (contiguous blocks, thread::scope) for every depth; each node a Box of the default allocator.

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

fn threads() -> i64 {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map(|p| p.get() as i64).unwrap_or(1))
}

fn main() {
    let n: i32 = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(21);
    let nt = threads();
    let min_depth = 4;
    let max_depth = if n < min_depth + 2 { min_depth + 2 } else { n };
    let stretch = max_depth + 1;
    println!("stretch tree of depth {}\t check: {}", stretch, check(&make(stretch)));
    let long_lived = make(max_depth);
    let mut d = min_depth;
    while d <= max_depth {
        let iterations: i64 = 1 << (max_depth - d + min_depth);
        let c: i64 = thread::scope(|scope| {
            let running: Vec<_> = (0..nt)
                .map(|t| {
                    let count = iterations * (t + 1) / nt - iterations * t / nt;
                    scope.spawn(move || (0..count).map(|_| check(&make(d))).sum::<i64>())
                })
                .collect();
            running.into_iter().map(|h| h.join().unwrap()).sum()
        });
        println!("{}\t trees of depth {}\t check: {}", iterations, d, c);
        d += 2;
    }
    println!("long lived tree of depth {}\t check: {}", max_depth, check(&long_lived));
}
