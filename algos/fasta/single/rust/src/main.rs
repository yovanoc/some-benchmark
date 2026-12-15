// fasta, single-threaded, the plain algorithm of the single-thread table (see single/README.md): one
// linear congruential generator stepped once per nucleotide, the nucleotide chosen by a linear
// search in the cumulative probabilities, the lines of 60 written one by one through a BufWriter
// of the standard library (default capacity).

use std::io::{self, BufWriter, Write};

const IM: u32 = 139968;
const IA: u32 = 3877;
const IC: u32 = 29573;
const LINE: usize = 60;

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

fn random(out: &mut impl Write, rng: &mut Random, header: &str, symbols: &[u8], probabilities: &[f64], mut count: usize) -> io::Result<()> {
    let mut cumulative = Vec::with_capacity(probabilities.len());
    let mut sum = 0.0;
    for p in probabilities {
        sum += p;
        cumulative.push(sum);
    }
    out.write_all(header.as_bytes())?;
    let k = symbols.len();
    let prefix_symbols = &symbols[..k - 1];
    let prefix_cumulative = &cumulative[..k - 1];
    let mut line = [0u8; LINE + 1];
    while count > 0 {
        let n = count.min(LINE);
        for c in &mut line[..n] {
            let r = rng.next();
            let mut symbol = symbols[k - 1];
            for (&candidate, &threshold) in prefix_symbols.iter().zip(prefix_cumulative) {
                if !(r >= threshold) {
                    symbol = candidate;
                    break;
                }
            }
            *c = symbol;
        }
        line[n] = b'\n';
        out.write_all(&line[..n + 1])?;
        count -= n;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn random_preserves_linear_selection_edges() {
        let threshold = Random(42).next();
        for (symbols, probabilities) in [
            (&b"abc"[..], &[0.0, f64::NAN, 1.0][..]),
            (&b"abc"[..], &[0.0, 0.0, 0.0][..]),
            (&b"abc"[..], &[1.0, 0.0, 0.0][..]),
            (&b"abc"[..], &[threshold, 1.0, 0.0][..]),
            (&b"a"[..], &[0.0][..]),
        ] {
            let mut actual = Vec::new();
            let mut rng = Random(42);
            random(&mut actual, &mut rng, "", symbols, probabilities, 61).unwrap();
            let mut expected = Vec::new();
            let mut rng = Random(42);
            for i in 0..61 {
                let r = rng.next();
                let mut sum = 0.0;
                let mut j = 0;
                while j < symbols.len() - 1 {
                    sum += probabilities[j];
                    if !(r >= sum) {
                        break;
                    }
                    j += 1;
                }
                expected.push(symbols[j]);
                if i == 59 || i == 60 {
                    expected.push(b'\n');
                }
            }
            assert_eq!(actual, expected);
        }
    }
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
