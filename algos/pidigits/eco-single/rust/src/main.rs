// pidigits, eco-single (SPEC.md, annex A.10): Gibbons' spigot on the BigInt of num-bigint (Rust has
// no multiprecision integers in its standard library), multiplications by a small integer through
// the library's u32 operators. For each term k: acc = (acc + 2 * num) * (2k + 1),
// den = den * (2k + 1), num = num * k; when num <= acc, d3 = (3 * num + acc) / den and
// d4 = (4 * num + acc) / den; when they agree, d3 is the next digit, printed (10 a line, then a tab
// and the count) and taken out: acc = (acc - d3 * den) * 10, num = num * 10.

use num_bigint::BigInt;
use num_traits::{One, ToPrimitive, Zero};
use std::io::{self, BufWriter, Write};

fn main() -> io::Result<()> {
    let n: usize = std::env::args().nth(1).and_then(|a| a.parse().ok()).unwrap_or(27);
    let mut out = BufWriter::new(io::stdout().lock());
    let mut num = BigInt::one();
    let mut acc = BigInt::zero();
    let mut den = BigInt::one();
    let mut k = 0u32;
    let mut i = 0;
    while i < n {
        k += 1;
        let k2 = 2 * k + 1;
        acc = (acc + &num * 2u32) * k2;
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
        let digit = d3.to_u32().unwrap();
        write!(out, "{digit}")?;
        i += 1;
        if i % 10 == 0 {
            writeln!(out, "\t:{i}")?;
        }
        acc = (acc - &den * digit) * 10u32;
        num *= 10u32;
    }
    if i % 10 != 0 {
        writeln!(out, "{:w$}\t:{i}", "", w = 10 - i % 10)?;
    }
    out.flush()
}
