// The Computer Language Benchmarks Game, https://benchmarksgame-team.pages.debian.net/benchmarksgame/ — Revised BSD license.
// Arithmetic adapted from the existing pidigits-rust-4 reference; num-bigint replaces rug.
extern crate num_bigint;
extern crate num_traits;

use num_bigint::BigInt;
use num_traits::ToPrimitive;
use std::cmp;
use std::io::Write;

pub struct Context {
    q: BigInt,
    r: BigInt,
    t: BigInt,
    tmp1: BigInt,
    tmp2: BigInt,
    k: u32,
}

impl Context {
    pub fn new() -> Context {
        Context {
            q: BigInt::from(1),
            r: BigInt::from(0),
            t: BigInt::from(1),
            tmp1: BigInt::from(0),
            tmp2: BigInt::from(0),
            k: 0,
        }
    }

    pub fn next(&mut self) -> u8 {
        loop {
            self.next_term();
            if self.q > self.r {
                continue;
            }
            let d = self.extract(3);
            if d != self.extract(4) {
                continue;
            }

            self.produce(d);
            return d;
        }
    }

    fn next_term(&mut self) {
        self.k += 1;
        let k2 = self.k * 2 + 1;

        self.tmp1 = &self.q << 1;
        self.r += &self.tmp1;
        self.r *= k2;
        self.t *= k2;
        self.q *= self.k;
    }

    #[inline]
    fn extract(&mut self, nth: u32) -> u8 {
        if nth.is_power_of_two() {
            self.tmp1 = &self.q << nth.trailing_zeros();
        } else {
            self.tmp1 = &self.q * nth;
        }

        self.tmp2 = &self.tmp1 + &self.r;
        self.tmp1 = &self.tmp2 / &self.t;
        self.tmp1.to_u8().unwrap()
    }

    fn produce(&mut self, n: u8) {
        self.q *= 10u8;
        self.r -= &self.t * n;
        self.r *= 10u8;
    }
}

fn main() {
    let n: usize = std::env::args_os()
        .nth(1)
        .and_then(|s| s.into_string().ok())
        .and_then(|n| n.parse().ok())
        .unwrap_or(27);

    let mut ctx = Context::new();

    let mut line_buf = [0u8; 12];
    line_buf[10] = b'\t';
    line_buf[11] = b':';

    let mut output = Vec::with_capacity(n * 2);

    for d in (0..n).step_by(10) {
        let count = cmp::min(10, n - d);

        for i in 0..count {
            line_buf[i] = b'0' + ctx.next();
        }

        for i in count..10 {
            line_buf[i] = b' ';
        }

        output.extend_from_slice(&line_buf);
        let _ = writeln!(output, "{}", d + count);
    }

    let _ = std::io::stdout().write_all(&*output);
}
