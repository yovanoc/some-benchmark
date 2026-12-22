// mandelbrot, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// each pixel iterated on its own in scalar 64-bit floating point, at most 50 iterations with an
// escape test after each one, 8 pixels packed per byte, each row written through a BufWriter of
// the standard library (default capacity).

use std::io::{self, BufWriter, Write};

const ITERATIONS: u32 = 50;

fn main() -> io::Result<()> {
    let n: usize = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(200);
    let row_bytes = (n + 7) / 8;
    let inv = 2.0 / n as f64;
    let mut row = vec![0u8; row_bytes];
    let stdout = io::stdout();
    let mut out = BufWriter::new(stdout.lock());
    write!(out, "P4\n{} {}\n", n, n)?;
    for y in 0..n {
        let ci = y as f64 * inv - 1.0;
        row.fill(0);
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
        out.write_all(&row)?;
    }
    out.flush()
}
