// fannkuch-redux, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table,
// the n! permutations, in the counting order of the single-thread program, cut into 16 blocks of
// indices per thread, taken by BENCH_CPU std::threads (thread::scope) from an atomic counter
// (dynamic chunks); each block rebuilds the generator state at its start (factorial number system).

use std::sync::atomic::{AtomicI64, Ordering};
use std::thread;

fn block(n: usize, first: i64, last: i64) -> (i64, i32) {
    let (mut checksum, mut max_flips) = (0i64, 0i32);
    if first >= last {
        return (checksum, max_flips);
    }
    let mut perm = [0i32; 16];
    let mut perm1 = [0i32; 16];
    let mut count = [0i32; 16];
    for i in 0..n {
        perm1[i] = i as i32;
    }
    let mut idx = first;
    let mut f: i64 = (1..n as i64).product();
    for i in (1..n).rev() {
        let d = idx / f;
        idx %= f;
        count[i] = i as i32 + 1 - d as i32;
        for _ in 0..d {
            let p0 = perm1[0];
            for j in 0..i {
                perm1[j] = perm1[j + 1];
            }
            perm1[i] = p0;
        }
        f /= i as i64;
    }
    let mut r = 1;
    let mut p = first;
    loop {
        perm[..n].copy_from_slice(&perm1[..n]);
        let mut flips = 0;
        let mut k = perm[0] as usize;
        while k != 0 {
            let k2 = (k + 1) >> 1;
            for i in 0..k2 {
                perm.swap(i, k - i);
            }
            flips += 1;
            k = perm[0] as usize;
        }
        max_flips = max_flips.max(flips);
        checksum += if p % 2 == 0 { flips as i64 } else { -(flips as i64) };
        if p + 1 == last {
            return (checksum, max_flips);
        }
        loop {
            let p0 = perm1[0];
            for i in 0..r {
                perm1[i] = perm1[i + 1];
            }
            perm1[r] = p0;
            count[r] -= 1;
            if count[r] > 0 {
                break;
            }
            r += 1;
        }
        while r != 1 {
            count[r - 1] = r as i32;
            r -= 1;
        }
        p += 1;
    }
}

fn threads() -> i64 {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map(|p| p.get() as i64).unwrap_or(1))
}

fn main() {
    let n: usize = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(11);
    let nt = threads();
    let total: i64 = (1..=n as i64).product();
    let blocks = nt * 16;
    let next = AtomicI64::new(0);
    let (checksum, max_flips) = thread::scope(|scope| {
        let running: Vec<_> = (0..nt)
            .map(|_| {
                let next = &next;
                scope.spawn(move || {
                    let (mut c, mut m) = (0i64, 0i32);
                    loop {
                        let b = next.fetch_add(1, Ordering::Relaxed);
                        if b >= blocks {
                            return (c, m);
                        }
                        let (bc, bm) = block(n, total * b / blocks, total * (b + 1) / blocks);
                        c += bc;
                        m = m.max(bm);
                    }
                })
            })
            .collect();
        running.into_iter().map(|h| h.join().unwrap()).fold((0i64, 0i32), |(c, m), (bc, bm)| (c + bc, m.max(bm)))
    });
    print!("{}\nPfannkuchen({}) = {}\n", checksum, n, max_flips);
}
