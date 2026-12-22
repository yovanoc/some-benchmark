// fannkuch-redux, opt table (SPEC.md §5.4, annex A.3): a copy of the multi program, as §5.4 allows
// when no family gains 3 %; the trials and their measurements are in JOURNAL.md. Blocks of
// permutations taken from an atomic counter (family 1) took 0.98 × the multi's time on the bench
// machine: every permutation costs about the same, so the multi's static split is already balanced.
// n is read at run time (no constant for family 2), the one hot function is already inlined
// (family 4), the arrays are local (family 5), and nothing is boxed (family 6). The multi's
// description follows.
//
// fannkuch-redux, multi table (SPEC.md, annex A.3): the single's algorithm, with the n! permutations
// numbered in its counting order and split into T = BENCH_CPU contiguous blocks of indices
// [n!*t/T, n!*(t+1)/T) (64-bit bounds), one std thread per block (thread::scope), created once and
// joined. Each thread rebuilds the generator state at the first index of its block (factorial number
// system), then flips each permutation element by element as the single does; the sign of a
// permutation's flips in the checksum follows its global index. The checksums are added and the
// maximums combined on the main thread.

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
            for i in 0..(k + 1) / 2 {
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
    let (checksum, max_flips) = thread::scope(|scope| {
        let running: Vec<_> = (0..nt)
            .map(|t| scope.spawn(move || block(n, total * t / nt, total * (t + 1) / nt)))
            .collect();
        running.into_iter().map(|h| h.join().unwrap()).fold((0i64, 0i32), |(c, m), (bc, bm)| (c + bc, m.max(bm)))
    });
    print!("{}\nPfannkuchen({}) = {}\n", checksum, n, max_flips);
}
