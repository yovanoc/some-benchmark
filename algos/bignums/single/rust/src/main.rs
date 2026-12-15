// bignums, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// 6000!, fib(100000), sqrt(2) and e to 1000 decimals on multiprecision integers (Newton and a
// fixed-point series), each converted to decimal text, the whole repeated r times, with the
// multiprecision integers of the num-bigint crate (BigUint): Rust has none in its standard library.

use num_bigint::BigUint;
use num_traits::One;

fn decimals(name: &str, t: &str) -> String {
    format!("{}: {}.{} ... {}", name, &t[..1], &t[1..11], &t[t.len() - 20..])
}

fn factorial() -> String {
    let mut f = BigUint::one();
    for k in 2..=6000u32 {
        f *= k;
    }
    let t = f.to_string();
    let sum: u64 = t.bytes().map(|c| (c - b'0') as u64).sum();
    format!("6000!: {} digits, sum {}", t.len(), sum)
}

fn fibonacci() -> String {
    let mut a = BigUint::from(0u32);
    let mut b = BigUint::one();
    for _ in 0..100000 {
        a += &b;
        std::mem::swap(&mut a, &mut b);
    }
    let t = a.to_string();
    format!("fib(100000): {} digits, last {}", t.len(), &t[t.len() - 20..])
}

fn sqrt2() -> String {
    let s = BigUint::from(10u32).pow(2000) * 2u32;
    let mut x = BigUint::from(10u32).pow(999) * 14u32;
    for _ in 0..12 {
        x = (&x + &s / &x) / 2u32;
    }
    decimals("sqrt(2)", &x.to_string())
}

fn euler() -> String {
    let one = BigUint::from(10u32).pow(1010);
    let mut term = one.clone();
    let mut e = one;
    for k in 1..460u32 {
        term /= k;
        e += &term;
    }
    e /= BigUint::from(10u32).pow(10);
    decimals("e", &e.to_string())
}

fn main() {
    let r: usize = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(1);
    let mut lines = Vec::new();
    for _ in 0..r {
        lines = vec![factorial(), fibonacci(), sqrt2(), euler()];
    }
    for line in lines {
        println!("{}", line);
    }
}
