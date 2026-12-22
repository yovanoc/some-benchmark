// mandelbrot, langage pur, opt (SPEC.md, annex A.8 and §5.4): the single algorithm (each pixel
// iterated on its own in scalar 64-bit floating point, at most 50 iterations, escape test after
// each one, 8 pixels per byte) on standard threads with a dynamic split (§5.4, family 1): the
// image, kept in memory, is cut into about 64 * T blocks of contiguous rows, and T = BENCH_CPU
// threads (default: the logical processors; std::thread::scope) take them one at a time, so the
// heavy rows across the middle of the set are shared out instead of falling to the middle blocks
// of the multi's static split. The main thread then writes the image row by row through the
// standard BufWriter (default capacity), as the single does.

use std::io::{self, BufWriter, Write};
use std::sync::Mutex;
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
    let block_rows = n.div_ceil(64 * nt).max(1);
    // Safe Rust hands out disjoint &mut blocks through a shared iterator: one lock per block.
    let blocks = Mutex::new(image.chunks_mut(block_rows * row_bytes).enumerate());
    thread::scope(|scope| {
        for _ in 0..nt {
            scope.spawn(|| loop {
                let next = blocks.lock().unwrap().next();
                let Some((b, block)) = next else { break };
                rows(n, b * block_rows, block);
            });
        }
    });
    let mut out = BufWriter::new(io::stdout().lock());
    write!(out, "P4\n{} {}\n", n, n)?;
    for row in image.chunks(row_bytes) {
        out.write_all(row)?;
    }
    out.flush()
}
