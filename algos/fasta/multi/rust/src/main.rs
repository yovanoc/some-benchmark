// fasta, multithreaded, the plain algorithm of the multi-thread table (see multi/README.md): the
// single-thread algorithm by blocks of 1024 lines; for each block the main thread steps the linear
// congruential generator once per nucleotide, BENCH_CPU threads (contiguous runs of lines, created
// then joined for every block) choose the nucleotides by the linear search of the single program,
// then the main thread writes the block.

use std::io::{self, BufWriter, Write};
use std::thread;

const IM: u32 = 139968;
const IA: u32 = 3877;
const IC: u32 = 29573;
const LINE: usize = 60;
const BLOCK_LINES: usize = 1024;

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

fn lines(r: &[f64], out: &mut [u8], cumulative: &[f64], symbols: &[u8]) {
    let k = symbols.len();
    let prefix_symbols = &symbols[..k - 1];
    let prefix_cumulative = &cumulative[..k - 1];
    for (values, line) in r.chunks(LINE).zip(out.chunks_mut(LINE + 1)) {
        for (c, &x) in line.iter_mut().zip(values) {
            let mut symbol = symbols[k - 1];
            for (&candidate, &threshold) in prefix_symbols.iter().zip(prefix_cumulative) {
                if !(x >= threshold) {
                    symbol = candidate;
                    break;
                }
            }
            *c = symbol;
        }
        line[values.len()] = b'\n';
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lines_preserve_selection_edges() {
        let values = [0.0, 0.5, 1.0, f64::NAN];
        for (symbols, cumulative) in [
            (&b"abc"[..], &[0.5, f64::NAN, 1.0][..]),
            (&b"abc"[..], &[0.0, 0.0, 0.0][..]),
            (&b"a"[..], &[0.0][..]),
        ] {
            let mut actual = [0; 5];
            lines(&values, &mut actual, cumulative, symbols);
            let mut expected = Vec::new();
            for &x in &values {
                let mut j = 0;
                while j < symbols.len() - 1 && x >= cumulative[j] {
                    j += 1;
                }
                expected.push(symbols[j]);
            }
            expected.push(b'\n');
            assert_eq!(actual.as_slice(), expected);
        }
    }
}

fn random(out: &mut impl Write, rng: &mut Random, header: &str, symbols: &[u8], probabilities: &[f64], mut count: usize) -> io::Result<()> {
    let mut cumulative = Vec::with_capacity(probabilities.len());
    let mut sum = 0.0;
    for p in probabilities {
        sum += p;
        cumulative.push(sum);
    }
    out.write_all(header.as_bytes())?;
    let nt = threads();
    let mut r = vec![0.0f64; BLOCK_LINES * LINE];
    let mut block = vec![0u8; BLOCK_LINES * (LINE + 1)];
    while count > 0 {
        let m = count.min(BLOCK_LINES * LINE);
        let nl = (m + LINE - 1) / LINE;
        for x in &mut r[..m] {
            *x = rng.next();
        }
        let cumulative = &cumulative[..];
        let values = &r[..m];
        thread::scope(|scope| {
            let mut rest = &mut block[..m + nl];
            let mut first = 0;
            for t in 0..nt {
                let last = nl * (t + 1) / nt;
                let end = (last * LINE).min(m);
                let (part, tail) = rest.split_at_mut(end - first * LINE + (last - first));
                rest = tail;
                let vals = &values[first * LINE..end];
                scope.spawn(move || lines(vals, part, cumulative, symbols));
                first = last;
            }
        });
        out.write_all(&block[..m + nl])?;
        count -= m;
    }
    Ok(())
}

fn main() -> io::Result<()> {
    let n: usize = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(1000);
    let stdout = io::stdout();
    let mut out = BufWriter::new(stdout.lock());
    let mut rng = Random(42);
    repeat(&mut out, ">ONE Homo sapiens alu\n", n * 2)?;
    random(&mut out, &mut rng, ">TWO IUB ambiguity codes\n", b"acgtBDHKMNRSVWY",
        &[0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02], n * 3)?;
    random(&mut out, &mut rng, ">THREE Homo sapiens frequency\n", b"acgt",
        &[0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008], n * 5)?;
    out.flush()
}
