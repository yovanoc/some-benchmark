// mandelbrot, optimized table (see SPEC.md, section 5.4), the multi-thread algorithm: the single-thread
// algorithm on blocks of contiguous rows (64 per thread) taken dynamically by BENCH_CPU
// std::threads (thread::scope) from a shared iterator behind a Mutex (thread::scope), the image
// kept in memory and written once all the threads are joined.

use std::io::{self, Write};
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
    let stdout = io::stdout();
    let mut out = stdout.lock();
    write!(out, "P4\n{} {}\n", n, n)?;
    out.write_all(&image)?;
    out.flush()
}
