// fasta, multi table (SPEC.md, annex A.4): the single program's algorithm, with the random
// sequences in blocks of B = 16384 lines of 60. For each block the main thread steps the one
// generator once per nucleotide, in order; then T threads (BENCH_CPU, created then joined for each
// block) each choose the nucleotides of a contiguous run of lines, L*t/T to L*(t+1)/T, by the
// single's linear search into the block buffer; then the main thread writes the block in one write.
// The ALU repeat stays on the main thread, line by line.

use std::io::{self, BufWriter, Write};
use std::thread;

const IM: u32 = 139968;
const IA: u32 = 3877;
const IC: u32 = 29573;
const LINE: usize = 60;
const BLOCK_LINES: usize = 16384;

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

// The nucleotides of whole lines: the draws in r, the lines of 61 bytes in out.
fn lines(r: &[f64], out: &mut [u8], cumulative: &[f64], symbols: &[u8]) {
    let thresholds = &cumulative[..symbols.len() - 1];
    for (values, line) in r.chunks(LINE).zip(out.chunks_mut(LINE + 1)) {
        for (c, &x) in line.iter_mut().zip(values) {
            let mut j = 0;
            while j < thresholds.len() && x >= thresholds[j] {
                j += 1;
            }
            *c = symbols[j];
        }
        line[values.len()] = b'\n';
    }
}

fn random(out: &mut impl Write, rng: &mut Random, nt: usize, header: &str, symbols: &[u8], probabilities: &[f64], mut count: usize) -> io::Result<()> {
    let mut cumulative = Vec::with_capacity(probabilities.len());
    let mut sum = 0.0;
    for p in probabilities {
        sum += p;
        cumulative.push(sum);
    }
    out.write_all(header.as_bytes())?;
    let mut r = vec![0.0f64; BLOCK_LINES * LINE];
    let mut block = vec![0u8; BLOCK_LINES * (LINE + 1)];
    while count > 0 {
        let m = count.min(BLOCK_LINES * LINE);
        let nl = m.div_ceil(LINE);
        for x in &mut r[..m] {
            *x = rng.next();
        }
        let cumulative = &cumulative[..];
        let values = &r[..m];
        thread::scope(|scope| {
            let mut rest = &mut block[..m + nl];
            for t in 0..nt {
                let (first, last) = (nl * t / nt, nl * (t + 1) / nt);
                let end = (last * LINE).min(m);
                let (part, tail) = rest.split_at_mut(end + last - first * (LINE + 1));
                rest = tail;
                let vals = &values[first * LINE..end];
                scope.spawn(move || lines(vals, part, cumulative, symbols));
            }
        });
        out.write_all(&block[..m + nl])?;
        count -= m;
    }
    Ok(())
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
