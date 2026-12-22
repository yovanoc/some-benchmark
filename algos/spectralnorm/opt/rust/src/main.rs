// spectral-norm, opt table (SPEC.md §5.4, annex A.13): a copy of the multi program, as §5.4
// allows when no family gains 3 %; the trials and their measurements are in JOURNAL.md. With
// threads created once and a std Barrier (family 1), the 40 matrix-vector products took
// 0.998 × the multi's time on the bench machine: about 120 thread creations for a second
// of computing (JOURNAL.md). A(i, j) is already inlined by the compiler (family 4) and the
// vectors are already slices of f64 (families 3 and 6). The multi's description follows.
//
// spectral-norm, multi table (SPEC.md, annex A.13): the single's algorithm (A(i, j) divided for each
// element, one scalar sum per row in the order j = 0 … n-1), with each of the 40 matrix-vector
// products split into T = BENCH_CPU blocks of contiguous rows [n*t/T, n*(t+1)/T), one std thread per
// block, created then joined for every product (thread::scope). The dot products and the output are
// computed on the main thread as in the single, so the result does not depend on T.

use std::thread;

fn a(i: usize, j: usize) -> f64 {
    1.0 / ((i + j) * (i + j + 1) / 2 + i + 1) as i64 as f64 // signed: one cvtsi2sd on x86-64-v1, as C int; usize→f64 takes several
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
    let mut tmp = vec![0.0; n];
    for _ in 0..10 {
        product(nt, &u, &mut tmp, false);
        product(nt, &tmp, &mut v, true);
        product(nt, &v, &mut tmp, false);
        product(nt, &tmp, &mut u, true);
    }
    let (mut vbv, mut vv) = (0.0, 0.0);
    for i in 0..n {
        vbv += u[i] * v[i];
        vv += v[i] * v[i];
    }
    println!("{:.9}", (vbv / vv).sqrt());
}
