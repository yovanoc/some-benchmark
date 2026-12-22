// bignums, eco-single (SPEC.md, annex A.1): four computations on the BigUint of num-bigint (Rust has
// no multiprecision integers in its standard library), each converted to decimal text by the
// library: 6000! (f = f * k for k = 2..6000), fib(100000) ((a, b) = (b, a + b)), sqrt(2) to 1000
// decimals (s = 2 * 10^2000, x = 14 * 10^999, twelve Newton steps x = (x + s / x) / 2) and e to
// 1000 decimals (term = 10^1010, e = term, then term = term / k and e = e + term for k = 1..459,
// and e = e / 10^10). The four run r times on one thread; the lines of the last round are printed,
// then the total length of the 4r decimal texts.

use num_bigint::BigUint;
use num_traits::{One, Zero};

fn decimals(name: &str, t: &str) -> String {
    format!("{name}: {}.{} ... {}", &t[..1], &t[1..11], &t[t.len() - 20..])
}

// Each computation returns its line and the length of its decimal text.

fn factorial() -> (String, usize) {
    let mut f = BigUint::one();
    for k in 2..=6000u32 {
        f *= k;
    }
    let t = f.to_string();
    let sum: u32 = t.bytes().map(|c| (c - b'0') as u32).sum();
    (format!("6000!: {} digits, sum {sum}", t.len()), t.len())
}

fn fibonacci() -> (String, usize) {
    let mut a = BigUint::zero();
    let mut b = BigUint::one();
    for _ in 0..100_000 {
        let c = a + &b;
        a = std::mem::replace(&mut b, c);
    }
    let t = a.to_string();
    (format!("fib(100000): {} digits, last {}", t.len(), &t[t.len() - 20..]), t.len())
}

fn sqrt2() -> (String, usize) {
    let s = BigUint::from(10u32).pow(2000) * 2u32;
    let mut x = BigUint::from(10u32).pow(999) * 14u32;
    for _ in 0..12 {
        x = (&x + &s / &x) / 2u32;
    }
    let t = x.to_string();
    (decimals("sqrt(2)", &t), t.len())
}

fn euler() -> (String, usize) {
    let mut term = BigUint::from(10u32).pow(1010);
    let mut e = term.clone();
    for k in 1..=459u32 {
        term /= k;
        e += &term;
    }
    e /= BigUint::from(10u32).pow(10);
    let t = e.to_string();
    (decimals("e", &t), t.len())
}

fn main() {
    let r: u32 = std::env::args().nth(1).and_then(|a| a.parse().ok()).unwrap_or(1);
    let mut last: [(String, usize); 4] = Default::default();
    let mut digits = 0;
    for _ in 0..r {
        last = [factorial(), fibonacci(), sqrt2(), euler()];
        digits += last.iter().map(|(_, len)| len).sum::<usize>();
    }
    for (line, _) in &last {
        println!("{line}");
    }
    println!("digits: {digits}");
}
