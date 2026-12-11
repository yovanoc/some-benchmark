// The Computer Language Benchmarks Game, https://benchmarksgame-team.pages.debian.net/benchmarksgame/ — Revised BSD license. Source: program/fannkuchredux-rust-6.html
// The Computer Language Benchmarks Game
// https://salsa.debian.org/benchmarksgame-team/benchmarksgame/
//
// Contributed by Henry Jayakusuma
// Inspired by C++ #6 SIMD implementation by Andrei Simion

use std::cmp::max;

fn advance_array(array: &mut [u8; 16], count: &mut [u8; 16], n: usize) -> bool {
    for layer in 1..n {
        array[..layer + 1].rotate_left(1);
        count[layer] += 1;
        if count[layer] <= layer as u8 {
            return true;
        }
        count[layer] = 0;
    }
    false
}

fn fannkuchredux(n: usize) -> (i32, i32) {
    assert!(n <= 16);

    if n == 0 || n == 1 {
        return (0, 0);
    }
    if n == 2 {
        return (-1, 1);
    }

    let mut current = [0u8; 16];
    for (i, value) in current.iter_mut().enumerate().take(n) {
        *value = i as u8;
    }
    let mut count = [0u8; 16];
    let (mut checksum, mut max_rev) = (0, 0);

    loop {
        if current[0] > 0 {
            let mut permutation = current;
            let mut first = permutation[0];
            let mut rev_count = 0;
            while first > 0 {
                let next = permutation[first as usize];
                permutation[..=first as usize].reverse();
                first = next;
                rev_count += 1;
            }
            checksum += if count[1] == 0 { rev_count } else { -rev_count };
            max_rev = max(max_rev, rev_count);
        }

        if !advance_array(&mut current, &mut count, n) {
            break;
        }
    }

    (checksum, max_rev)
}

pub fn main() {
    let n = std::env::args().nth(1)
        .and_then(|n| n.parse().ok())
        .unwrap_or(7);
    let (checksum, max_rev) = fannkuchredux(n);
    println!("{}\nPfannkuchen({}) = {}", checksum, n, max_rev);
}
