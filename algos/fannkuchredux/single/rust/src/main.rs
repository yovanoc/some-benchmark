// fannkuch-redux, single table (SPEC.md, annex A.3), one thread: the n! permutations of 0..n-1 in
// the counting order of the annex (perm1 rotated by the counters count), one by one; each is copied
// into perm and its prefix perm[0..=k], k = perm[0], reversed element by element until perm[0] is 0.
// Prints the checksum (flips added for even permutation indices, subtracted for odd ones) and the
// maximum number of flips.

fn main() {
    let n: i32 = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(11);
    let nu = n as usize;
    let mut perm = [0i32; 16];
    let mut perm1 = [0i32; 16];
    let mut count = [0i32; 16];
    let (mut max_flips, mut checksum, mut perm_count) = (0i32, 0i32, 0i32);
    let mut r = n;
    for i in 0..nu {
        perm1[i] = i as i32;
    }
    loop {
        while r != 1 {
            count[(r - 1) as usize] = r;
            r -= 1;
        }
        perm[..nu].copy_from_slice(&perm1[..nu]);
        let mut flips = 0;
        loop {
            let k = perm[0];
            if k == 0 {
                break;
            }
            for i in 0..(k + 1) / 2 {
                perm.swap(i as usize, (k - i) as usize);
            }
            flips += 1;
        }
        max_flips = max_flips.max(flips);
        checksum += if perm_count % 2 == 0 { flips } else { -flips };
        loop {
            if r == n {
                print!("{}\nPfannkuchen({}) = {}\n", checksum, n, max_flips);
                return;
            }
            let p0 = perm1[0];
            for i in 0..r as usize {
                perm1[i] = perm1[i + 1];
            }
            perm1[r as usize] = p0;
            count[r as usize] -= 1;
            if count[r as usize] > 0 {
                break;
            }
            r += 1;
        }
        perm_count += 1;
    }
}
