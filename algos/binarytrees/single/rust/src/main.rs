// binarytrees, single table (SPEC.md, annex A.2), on one thread. Perfect binary trees whose nodes
// hold their two children and nothing else, one Box per node (the default allocator, the system
// malloc), the node allocated before its children, left then right. check counts the nodes
// recursively; each tree is freed node by node (recursive drop) as soon as it is checked. A stretch
// tree of depth maxD + 1, then a long-lived tree of depth maxD kept to the end, then
// 2^(maxD - d + minD) trees of each depth d = minD, minD + 2, ..., maxD.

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

fn main() {
    let n: i32 = std::env::args().nth(1).map_or(21, |a| a.parse().expect("n: an integer"));
    let min_depth = 4;
    let max_depth = n.max(min_depth + 2);
    let stretch = max_depth + 1;

    let t = make(stretch);
    println!("stretch tree of depth {stretch}\t check: {}", check(&t));
    drop(t);

    let long_lived = make(max_depth);
    for d in (min_depth..=max_depth).step_by(2) {
        let it: i64 = 1 << (max_depth - d + min_depth);
        let mut c = 0;
        for _ in 0..it {
            let t = make(d);
            c += check(&t);
        }
        println!("{it}\t trees of depth {d}\t check: {c}");
    }
    println!("long lived tree of depth {max_depth}\t check: {}", check(&long_lived));
}
