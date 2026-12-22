// mandelbrot, langage pur, multi (SPEC.md, annex A.8): the single algorithm (each pixel iterated on
// its own in scalar 64-bit floating point, at most 50 iterations, escape test after each one, 8
// pixels per byte) with the rows split into T = BENCH_CPU (default: the logical processors) static
// contiguous blocks: thread t (std::thread::scope, created once then joined) computes rows n*t/T to
// n*(t+1)/T - 1 straight into the image kept in memory, which the main thread then writes at once
// after the header.

use std::io::{self, Write};
use std::thread;

const ITERATIONS: u32 = 50;

fn threads() -> usize {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map(|p| p.get()).unwrap_or(1))
}

fn rows(n: usize, first: usize, block: &mut [u8]) {
    let row_bytes = (n + 7) / 8;
    let inv = 2.0 / n as f64;
    for (k, row) in block.chunks_mut(row_bytes).enumerate() {
        let ci = (first + k) as f64 * inv - 1.0;
        for x in 0..n {
            let cr = x as f64 * inv - 1.5;
            let (mut zr, mut zi, mut tr, mut ti) = (0.0f64, 0.0f64, 0.0f64, 0.0f64);
            let mut i = 0;
            while i < ITERATIONS && tr + ti <= 4.0 {
                zi = 2.0 * zr * zi + ci;
                zr = tr - ti + cr;
                tr = zr * zr;
                ti = zi * zi;
                i += 1;
            }
            if tr + ti <= 4.0 {
                row[x / 8] |= 0x80 >> (x % 8);
            }
        }
    }
}

fn main() -> io::Result<()> {
    let n: usize = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(200);
    let row_bytes = (n + 7) / 8;
    let nt = threads();
    let mut image = vec![0u8; row_bytes * n];
    thread::scope(|scope| {
        let mut rest = &mut image[..];
        let mut first = 0;
        for t in 0..nt {
            let last = n * (t + 1) / nt;
            let (block, tail) = rest.split_at_mut((last - first) * row_bytes);
            rest = tail;
            let start = first;
            scope.spawn(move || rows(n, start, block));
            first = last;
        }
    });
    let mut out = io::stdout().lock();
    write!(out, "P4\n{} {}\n", n, n)?;
    out.write_all(&image)?;
    out.flush()
}
