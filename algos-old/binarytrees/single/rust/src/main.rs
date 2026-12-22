// binary-trees, single-threaded, the plain algorithm shared by every program of the single-thread
// table (see single/README.md): each node is a Box of the default allocator (the system malloc), each tree
// is freed node by node when it is dropped, no pool and no arena.

struct Node {
    left: Option<Box<Node>>,
    right: Option<Box<Node>>,
}

// The node is allocated before its children (left, then right), in the order of the C program.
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

fn main() {
    let n: i32 = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(21);
    let min_depth = 4;
    let max_depth = if n < min_depth + 2 { min_depth + 2 } else { n };
    let stretch = max_depth + 1;
    {
        let s = make(stretch);
        println!("stretch tree of depth {}\t check: {}", stretch, check(&s));
    }
    let long_lived = make(max_depth);
    let mut d = min_depth;
    while d <= max_depth {
        let iterations: i64 = 1 << (max_depth - d + min_depth);
        let mut c = 0;
        for _ in 0..iterations {
            let t = make(d);
            c += check(&t);
        }
        println!("{}\t trees of depth {}\t check: {}", iterations, d, c);
        d += 2;
    }
    println!("long lived tree of depth {}\t check: {}", max_depth, check(&long_lived));
}
