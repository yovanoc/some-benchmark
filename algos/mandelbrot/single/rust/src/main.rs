// mandelbrot, langage pur, single (SPEC.md, annex A.8): an n x n bitmap of the Mandelbrot set,
// written as a binary PBM. Each pixel c = (x * inv - 1.5, y * inv - 1.0), inv = 2 / n, is iterated
// on its own in scalar 64-bit floating point, z = z^2 + c from z = 0, at most 50 times, with the
// escape test after each iteration; a pixel still inside sets its bit in the row (leftmost pixel in
// the most significant bit). One thread; each row goes through the standard BufWriter (default
// capacity) as soon as it is computed.

use std::io::{self, BufWriter, Write};

const ITERATIONS: u32 = 50;

fn main() -> io::Result<()> {
    let n: usize = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(200);
    let row_bytes = (n + 7) / 8;
    let inv = 2.0 / n as f64;
    let mut row = vec![0u8; row_bytes];
    let mut out = BufWriter::new(io::stdout().lock());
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
