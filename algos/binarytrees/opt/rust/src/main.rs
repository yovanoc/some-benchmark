// binarytrees, opt table (SPEC.md §5.4, annex A.2): a copy of the multi program, as §5.4
// allows when no family gains 3 %; the trials and their measurements are in JOURNAL.md. Blocks
// of trees of every depth taken one by one from an atomic counter, deepest first, the two big
// trees among the tasks (family 1), took 0.989 × the multi's time on the bench machine. Rust's
// standard library has no arena (family 7; bumpalo and typed_arena are third-party), and a
// node is already one Box of a struct (family 3). The multi's description follows.
//
// binarytrees, multi table (SPEC.md, annex A.2): the single's algorithm and trees (one Box per node
// from the default allocator, the node before its children, each tree freed node by node by a
// recursive drop as soon as it is checked). The stretch tree and the long-lived tree are made on
// the main thread; the 2^(maxD - d + minD) trees of each depth are split into T contiguous static
// blocks, thread t making it*(t+1)/T - it*t/T of them, on T standard threads (thread::scope)
// created then joined at every depth. T = BENCH_CPU, else the number of logical processors.

use std::thread;

struct Node {
    left: Option<Box<Node>>,
    right: Option<Box<Node>>,
}

fn make(d: i32) -> Box<Node> {
    let mut n = Box::new(Node { left: None, right: None });
    if d > 0 {
        n.left = Some(make(d - 1));
        n.right = Some(make(d - 1));
    }
    n
}

fn check(n: &Node) -> i64 {
    let Some(left) = &n.left else { return 1 };
    1 + check(left) + check(n.right.as_deref().unwrap())
}

fn threads() -> i64 {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map_or(1, |p| p.get() as i64))
}

fn main() {
    let n: i32 = std::env::args().nth(1).map_or(21, |a| a.parse().expect("n: an integer"));
    let nt = threads();
    let min_depth = 4;
    let max_depth = n.max(min_depth + 2);
    let stretch = max_depth + 1;

    let t = make(stretch);
    println!("stretch tree of depth {stretch}\t check: {}", check(&t));
    drop(t);

    let long_lived = make(max_depth);
    for d in (min_depth..=max_depth).step_by(2) {
        let it: i64 = 1 << (max_depth - d + min_depth);
        let c: i64 = thread::scope(|s| {
            let workers: Vec<_> = (0..nt)
                .map(|t| {
                    s.spawn(move || {
                        let mut c = 0;
                        for _ in 0..it * (t + 1) / nt - it * t / nt {
                            let a = make(d);
                            c += check(&a);
                        }
                        c
                    })
                })
                .collect();
            workers.into_iter().map(|w| w.join().unwrap()).sum()
        });
        println!("{it}\t trees of depth {d}\t check: {c}");
    }
    println!("long lived tree of depth {max_depth}\t check: {}", check(&long_lived));
}
