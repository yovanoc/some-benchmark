// fasta, opt table (SPEC.md §5.4, annex A.4): the single program's algorithm and output (one
// generator stepped once per nucleotide in output order, a linear search in the cumulative
// probabilities), with standard threads in a free split (family 1). The random sequences go by
// blocks of 16384 lines of 60, in a pipeline whose three stages run at once: one thread draws block
// k+1, the main thread writes block k-1, and every thread that is free chooses the nucleotides of
// block k, taking the next 256 lines from a shared iterator. The generator, sequential, sets the
// pace; in the multi program the search and the write wait for it, here they run beside it. At
// most BENCH_CPU threads, created then joined for each block; with one, the stages run in turn on
// the main thread. The ALU repeat stays on the main thread, line by line.

use std::io::{self, BufWriter, Write};
use std::mem;
use std::sync::Mutex;
use std::thread;

const IM: u32 = 139968;
const IA: u32 = 3877;
const IC: u32 = 29573;
const LINE: usize = 60;
const BLOCK: usize = 16384 * LINE;
const RUN_LINES: usize = 256;

const ALU: &[u8] = b"GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGG\
GAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGA\
CCAGCCTGGCCAACATGGTGAAACCCCGTCTCTACTAAAAAT\
ACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCA\
GCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAACCCGGG\
AGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCC\
AGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA";

struct Random(u32);

impl Random {
    fn next(&mut self) -> f64 {
        self.0 = (self.0 * IA + IC) % IM;
        self.0 as f64 / IM as f64
    }
}

fn repeat(out: &mut impl Write, header: &str, mut count: usize) -> io::Result<()> {
    out.write_all(header.as_bytes())?;
    let mut line = [0u8; LINE + 1];
    let mut pos = 0;
    while count > 0 {
        let n = count.min(LINE);
        for c in &mut line[..n] {
            *c = ALU[pos];
            pos = if pos + 1 == ALU.len() { 0 } else { pos + 1 };
        }
        line[n] = b'\n';
        out.write_all(&line[..n + 1])?;
        count -= n;
    }
    Ok(())
}

fn threads() -> usize {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map(|p| p.get()).unwrap_or(1))
}

fn draw(rng: &mut Random, r: &mut [f64]) {
    for x in r {
        *x = rng.next();
    }
}

// The nucleotides of whole lines: the draws in r, the lines of 61 bytes in out.
fn lines(r: &[f64], out: &mut [u8], cumulative: &[f64], symbols: &[u8]) {
    let k = symbols.len();
    for (values, line) in r.chunks(LINE).zip(out.chunks_mut(LINE + 1)) {
        for (c, &x) in line.iter_mut().zip(values) {
            let mut j = 0;
            while j < k - 1 && x >= cumulative[j] {
                j += 1;
            }
            *c = symbols[j];
        }
        line[values.len()] = b'\n';
    }
}

fn random(out: &mut impl Write, rng: &mut Random, nt: usize, header: &str, symbols: &[u8], probabilities: &[f64], count: usize) -> io::Result<()> {
    let mut cumulative = Vec::with_capacity(probabilities.len());
    let mut sum = 0.0;
    for p in probabilities {
        sum += p;
        cumulative.push(sum);
    }
    let cumulative = &cumulative[..];
    out.write_all(header.as_bytes())?;
    let size = BLOCK.min(count);
    let (mut r, mut r_next) = (vec![0.0f64; size], vec![0.0f64; size]);
    let (mut text, mut text_prev) = (vec![0u8; size + size.div_ceil(LINE)], vec![0u8; size + size.div_ceil(LINE)]);
    let mut prev = 0;
    draw(rng, &mut r);
    let mut start = 0;
    while start < count {
        let m = (count - start).min(BLOCK);
        let next = (count - start - m).min(BLOCK);
        let bytes = m + m.div_ceil(LINE);
        {
            let runs = Mutex::new(r[..m].chunks(RUN_LINES * LINE).zip(text[..bytes].chunks_mut(RUN_LINES * (LINE + 1))));
            let search = || loop {
                let run = runs.lock().unwrap().next();
                let Some((values, part)) = run else { break };
                lines(values, part, cumulative, symbols);
            };
            let (rng, r_next) = (&mut *rng, &mut r_next[..next]);
            thread::scope(|scope| -> io::Result<()> {
                if nt > 1 {
                    scope.spawn(move || {
                        draw(rng, r_next);
                        search();
                    });
                    for _ in 2..nt {
                        scope.spawn(search);
                    }
                } else {
                    draw(rng, r_next);
                }
                out.write_all(&text_prev[..prev])?;
                search();
                Ok(())
            })?;
        }
        mem::swap(&mut r, &mut r_next);
        mem::swap(&mut text, &mut text_prev);
        prev = bytes;
        start += m;
    }
    out.write_all(&text_prev[..prev])
}

fn main() -> io::Result<()> {
    let n: usize = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(1000);
    let nt = threads();
    let mut out = BufWriter::new(io::stdout().lock());
    let mut rng = Random(42);
    repeat(&mut out, ">ONE Homo sapiens alu\n", n * 2)?;
    random(&mut out, &mut rng, nt, ">TWO IUB ambiguity codes\n", b"acgtBDHKMNRSVWY",
        &[0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02], n * 3)?;
    random(&mut out, &mut rng, nt, ">THREE Homo sapiens frequency\n", b"acgt",
        &[0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008], n * 5)?;
    out.flush()
}
