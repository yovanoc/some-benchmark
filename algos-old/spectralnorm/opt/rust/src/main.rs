// spectral-norm, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table, each
// matrix-vector product split into BENCH_CPU blocks of contiguous rows, one std::thread per block,
// created then joined (thread::scope) for every product. The language has no thread pool to offer
// here beyond what the multi-thread program uses, and the rows all cost the same: the program is
// the one of the multi-thread table.

use std::thread;

fn a(i: usize, j: usize) -> f64 {
    1.0 / ((i + j) * (i + j + 1) / 2 + i + 1) as f64
}

fn threads() -> usize {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map(|p| p.get()).unwrap_or(1))
}

fn product(nt: usize, v: &[f64], out: &mut [f64], transposed: bool) {
    let n = v.len();
    thread::scope(|scope| {
        let mut rest = out;
        let mut from = 0;
        for t in 0..nt {
            let to = n * (t + 1) / nt;
            let (block, tail) = rest.split_at_mut(to - from);
            rest = tail;
            let start = from;
            scope.spawn(move || {
                for (k, o) in block.iter_mut().enumerate() {
                    let i = start + k;
                    let mut s = 0.0;
                    for (j, x) in v.iter().enumerate() {
                        s += if transposed { a(j, i) } else { a(i, j) } * x;
                    }
                    *o = s;
                }
            });
            from = to;
        }
    });
}

fn main() {
    let n: usize = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(5500);
    let nt = threads();
    let mut u = vec![1.0; n];
    let mut v = vec![0.0; n];
    let mut t = vec![0.0; n];
    for _ in 0..10 {
        product(nt, &u, &mut t, false);
        product(nt, &t, &mut v, true);
        product(nt, &v, &mut t, false);
        product(nt, &t, &mut u, true);
    }
    let (mut vbv, mut vv) = (0.0, 0.0);
    for i in 0..n {
        vbv += u[i] * v[i];
        vv += v[i] * v[i];
    }
    println!("{:.9}", (vbv / vv).sqrt());
}
