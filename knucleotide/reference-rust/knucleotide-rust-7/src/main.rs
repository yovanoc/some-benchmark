// The Computer Language Benchmarks Game, https://benchmarksgame-team.pages.debian.net/benchmarksgame/ — Revised BSD license. Source: program/knucleotide-rust-7.html
// The Computer Language Benchmarks Game
// https://salsa.debian.org/benchmarksgame-team/benchmarksgame/
//
// contributed by Alexander

extern crate futures;
extern crate tokio_threadpool;
extern crate itertools;
extern crate num;
extern crate hashbrown;

use futures::{Future, lazy};
use self::tokio_threadpool::ThreadPool;
use itertools::Itertools;
use num::{FromPrimitive, ToPrimitive};
use std::cmp::Ordering;
use std::sync::Arc;

type Map<T> = hashbrown::HashMap<T, u32>;

trait ShlXorMsk<T> {
    fn sh(a: T, x: u8, m: T) -> T;
    fn mask(len: usize) -> T;
}

impl ShlXorMsk<u8> for u8 {
    fn sh(a: u8, x: u8, m: u8) -> u8 {
        m & (a << 2) | x
    }
    fn mask(len: usize) -> u8 {
        ((1u16 << 2 * len) - 1) as u8
    }
}

impl ShlXorMsk<u16> for u16 {
    fn sh(a: u16, x: u8, m: u16) -> u16 {
        m & (a << 2) | (x as u16)
    }
    fn mask(len: usize) -> u16 {
        ((1u32 << 2 * len) - 1) as u16
    }
}

impl ShlXorMsk<u32> for u32 {
    fn sh(a: u32, x: u8, m: u32) -> u32 {
        m & (a << 2) | (x as u32)
    }
    fn mask(len: usize) -> u32 {
        ((1u64 << 2 * len) - 1) as u32
    }
}

impl ShlXorMsk<u64> for u64 {
    fn sh(a: u64, x: u8, m: u64) -> u64 {
        m & (a << 2) | (x as u64)
    }
    fn mask(len: usize) -> u64 {
        (1u64 << 2 * len) - 1
    }
}

fn match_key(k: u8) -> char {
    match k {
        0b00 => 'A',
        0b01 => 'C',
        0b10 => 'T',
        0b11 => 'G',
        _ => '_',
    }
}

fn print_stat(h: Map<u8>, seq_len: usize) {
    let total = h.values().sum::<u32>();

    let lexical_key = |k| (match_key(k >> 2), match_key(0b11 & k));
    h.into_iter()
        .sorted_by(|&(ref a, x), &(ref b, y)| {
            let ord1 = Ord::cmp(&y, &x);
            if ord1 == Ordering::Equal {
                lexical_key(*a).cmp(&lexical_key(*b))
            } else {
                ord1
            }
        })
        .for_each(|(k, v)| {
            if seq_len == 1 {
                println!("{} {:.3}", match_key(k), f64::from(v) * 100.0 / f64::from(total));
            } else {
                println!(
                    "{}{} {:.3}",
                    match_key(k >> 2),
                    match_key(0b11 & k),
                    f64::from(v) * 100.0 / f64::from(total)
                );
            };
        });
    println!();
}

fn print<
    T: FromPrimitive + ToPrimitive + Default + std::hash::Hash + std::cmp::Eq + ShlXorMsk<T> + Copy,
>(
    h: Map<T>,
    seq: &str,
) {
    let mask = T::from_u64((1u64 << (2 * seq.len() as u32)) - 1).unwrap();
    let k = seq.to_ascii_lowercase()
        .as_bytes()
        .iter()
        .map(|x| 0b11u8 & x >> 1)
        .fold(T::default(), |acc, x| T::sh(acc, x, mask));
    println!("{}\t{}", h.get(&k).unwrap_or(&0), seq);
}

fn freq<
    T: FromPrimitive + ToPrimitive + Default + std::hash::Hash + std::cmp::Eq + ShlXorMsk<T> + Copy,
>(
    s_vec: &[u8],
    len: usize,
) -> Map<T> {
    let mut h = Map::default();
    let mask = T::mask(len);
    let mut it = s_vec.iter();
    let mut a = it.by_ref()
        .take(len - 1)
        .fold(T::default(), |acc, &x| T::sh(acc, x, mask));
    for &x in it {
        a = T::sh(a, x, mask);
        *h.entry(a).or_insert(0) += 1;
    }
    h
}

// The short k-mers have at most 4096 possible keys.
fn freq_dense<T: FromPrimitive + std::hash::Hash + Eq>(s_vec: &[u8], len: usize) -> Map<T> {
    let mut counts = vec![0u32; 1 << (2 * len)];
    let mask = counts.len() - 1;
    let mut a = 0;
    for (i, &x) in s_vec.iter().enumerate() {
        a = (a << 2 | usize::from(x)) & mask;
        if i >= len - 1 {
            counts[a] += 1;
        }
    }
    counts.into_iter().enumerate().filter(|&(_, v)| v != 0)
        .map(|(i, v)| (T::from_usize(i).unwrap(), v)).collect()
}

fn get_seq<R: std::io::BufRead>(mut r: R, key: &[u8]) -> Vec<u8> {
    let mut res = Vec::with_capacity(65536);
    let mut line = Vec::with_capacity(64);

    loop {
        match r.read_until(b'\n', &mut line) {
            Ok(b) if b > 0 => if line.starts_with(key) { break },
            _ => break,
        }
        line.clear();
    }

    loop {
        line.clear();
        match r.read_until(b'\n', &mut line) {
            Ok(b) if b > 0 && !line.starts_with(b">") => {
                let content = line.strip_suffix(b"\n").unwrap_or(&line);
                let content = content.strip_suffix(b"\r").unwrap_or(content);
                res.extend(content.iter().map(|&x| 0b11 & x >> 1));
            }
            _ => break,
        }
    }

    res
}

pub fn calc<R: std::io::BufRead>(r: R) {
    let s_vec = get_seq(r, b">THREE");

    let pool = match bench_cpu() {
        Some(n) => tokio_threadpool::Builder::new().pool_size(n).build(),
        None => ThreadPool::new(),
    };

    let arc_vec = Arc::new(s_vec);
    let s1 = arc_vec.clone();
    let s2 = arc_vec.clone();
    let s3 = arc_vec.clone();
    let s4 = arc_vec.clone();
    let s5 = arc_vec.clone();
    let s6 = arc_vec.clone();
    let s7 = arc_vec.clone();
    let f7 = pool.spawn_handle(lazy(move || Ok::<_, ()>(freq(&s1, 18))));
    let f6 = pool.spawn_handle(lazy(move || Ok::<_, ()>(freq(&s2, 12))));
    let f5 = pool.spawn_handle(lazy(move || Ok::<_, ()>(freq_dense(&s3, 6))));
    let f4 = pool.spawn_handle(lazy(move || Ok::<_, ()>(freq_dense(&s4, 4))));
    let f3 = pool.spawn_handle(lazy(move || Ok::<_, ()>(freq_dense(&s5, 3))));
    let f2 = pool.spawn_handle(lazy(move || Ok::<_, ()>(freq_dense(&s6, 2))));
    let f1 = pool.spawn_handle(lazy(move || Ok::<_, ()>(freq_dense(&s7, 1))));
    print_stat(f1.wait().unwrap(), 1);
    print_stat(f2.wait().unwrap(), 2);
    print::<u8>(f3.wait().unwrap(), "GGT");
    print::<u8>(f4.wait().unwrap(), "GGTA");
    print::<u16>(f5.wait().unwrap(), "GGTATT");
    print::<u32>(f6.wait().unwrap(), "GGTATTTTAATT");
    print::<u64>(f7.wait().unwrap(), "GGTATTTTAATTTATAGT");
}

/// BENCH_CPU (benchmark harness): number of threads to use, when it holds a positive number.
fn bench_cpu() -> Option<usize> {
    ::std::env::var("BENCH_CPU").ok()
        .and_then(|v| v.trim().parse::<usize>().ok())
        .filter(|&n| n > 0)
}

fn main() {
    let stdin = std::io::stdin();
    calc(stdin.lock());
}

#[cfg(test)]
mod tests {
    use super::*;

    fn check_short_freqs(input: &[u8]) {
        for k in 1..=4 {
            assert_eq!(freq_dense::<u8>(input, k), freq::<u8>(input, k));
        }
        assert_eq!(freq_dense::<u16>(input, 6), freq::<u16>(input, 6));
    }

    #[test]
    fn dense_tables_match_every_short_window_count() {
        let mut input = [0; 6];
        for key in 0..4096 {
            for i in 0..6 {
                input[i] = ((key >> (2 * i)) & 3) as u8;
            }
            for len in 0..=input.len() {
                check_short_freqs(&input[..len]);
            }
        }
        let mut state = 0u32;
        let input: Vec<u8> = (0..100_000).map(|_| {
            state = state.wrapping_mul(1664525).wrapping_add(1013904223);
            (state >> 30) as u8
        }).collect();
        check_short_freqs(&input);
    }
}
