// reverse-complement, multi table (SPEC.md, annex A.12): the single program's algorithm (the whole
// input read into one buffer, each sequence compacted in place after its header line, one COMP
// lookup per nucleotide read from the end, each sequence written in one write), with the output of
// each sequence filled by T threads (BENCH_CPU, created then joined for each sequence), thread t
// taking the contiguous output lines L*t/T to L*(t+1)/T. Reading, splitting into lines and writing
// stay on the main thread.

use std::io::{self, BufRead, Read, Write};
use std::thread;

const LINE: usize = 60;

// Output lines first..last of the reverse complement of seq; out starts at line first.
fn fill(comp: &[u8; 256], seq: &[u8], out: &mut [u8], first: usize, last: usize) {
    let len = seq.len();
    let base = first * (LINE + 1);
    for l in first..last {
        let end = (LINE * (l + 1)).min(len);
        for i in LINE * l..end {
            out[i + l - base] = comp[seq[len - 1 - i] as usize];
        }
        out[end + l - base] = b'\n';
    }
}

fn threads() -> usize {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map(|p| p.get()).unwrap_or(1))
}

fn flush(out: &mut impl Write, comp: &[u8; 256], seq: &[u8], nt: usize) -> io::Result<()> {
    let lines = seq.len().div_ceil(LINE);
    let mut buffer = vec![0u8; seq.len() + lines];
    thread::scope(|scope| {
        let mut rest = &mut buffer[..];
        for t in 0..nt {
            let (first, last) = (lines * t / nt, lines * (t + 1) / nt);
            let (part, tail) = rest.split_at_mut((LINE * last).min(seq.len()) + last - first * (LINE + 1));
            rest = tail;
            scope.spawn(move || fill(comp, seq, part, first, last));
        }
    });
    out.write_all(&buffer)
}

fn main() -> io::Result<()> {
    let nt = threads();
    let mut comp = [0u8; 256];
    for (i, c) in comp.iter_mut().enumerate() {
        *c = i as u8;
    }
    for (&f, &t) in b"ACBDGHKMNSRUTWVYacbdghkmnsrutwvy".iter().zip(b"TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR") {
        comp[f as usize] = t;
    }
    let mut input = Vec::new();
    io::stdin().lock().read_to_end(&mut input)?;
    let mut out = io::stdout().lock();
    // The sequence being read, compacted in input[start..end].
    let mut seq: Option<(usize, usize)> = None;
    let mut pos = 0;
    while pos < input.len() {
        let mut line = &input[pos..];
        let n = line.skip_until(b'\n')?;
        let eol = pos + n - usize::from(input[pos + n - 1] == b'\n');
        let next = (eol + 1).min(input.len());
        if input[pos] == b'>' {
            if let Some((start, end)) = seq {
                flush(&mut out, &comp, &input[start..end], nt)?;
            }
            out.write_all(&input[pos..next])?;
            seq = Some((next, next));
        } else if let Some((_, end)) = &mut seq {
            input.copy_within(pos..eol, *end);
            *end += eol - pos;
        }
        pos = next;
    }
    if let Some((start, end)) = seq {
        flush(&mut out, &comp, &input[start..end], nt)?;
    }
    out.flush()
}
