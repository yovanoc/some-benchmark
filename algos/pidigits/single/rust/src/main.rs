// pidigits, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// the spigot of Gibbons (num, acc, den), one term per step and one digit test with two
// divisions, with the multiprecision integers of the num-bigint crate (BigInt): Rust has none in its standard library.

use num_bigint::BigInt;
use num_traits::{One, ToPrimitive, Zero};
use std::io::{self, Write};

fn main() -> io::Result<()> {
    let n: usize = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(27);
    let stdout = io::stdout();
    let mut out = stdout.lock();
    let mut num = BigInt::one();
    let mut acc = BigInt::zero();
    let mut den = BigInt::one();
    let mut line = [b' '; 10];
    let mut i = 0;
    let mut k: u32 = 0;
    while i < n {
        k += 1;
        let k2 = 2 * k + 1;
        acc += &num * 2u32;
        acc *= k2;
        den *= k2;
        num *= k;
        if num > acc {
            continue;
        }
        let d3 = (&num * 3u32 + &acc) / &den;
        let d4 = (&num * 4u32 + &acc) / &den;
        if d3 != d4 {
            continue;
        }
        let digit = d3.to_u8().unwrap() as u32;
        line[i % 10] = b'0' + digit as u8;
        i += 1;
        if i % 10 == 0 {
            out.write_all(&line)?;
            writeln!(out, "\t:{}", i)?;
        }
        acc = (acc - &den * digit) * 10u32;
        num *= 10u32;
    }
    if i % 10 != 0 {
        for c in &mut line[i % 10..] {
            *c = b' ';
        }
        out.write_all(&line)?;
        writeln!(out, "\t:{}", i)?;
    }
    out.flush()
}
