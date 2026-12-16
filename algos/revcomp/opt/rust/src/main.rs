// reverse-complement, optimized table (see algos/OPT.md): the algorithm of the multi-thread table,
// the single-thread algorithm, whose complement of each sequence is split into BENCH_CPU contiguous
// runs of output lines, one thread per run, created then joined for every sequence; reading,
// gathering and writing stay on the main thread. Three sequences and a run dominated by input and
// output: a pool gains nothing here, the program is the one of the multi-thread table.

use std::io::{self, Read, Write};
use std::thread;

const LINE: usize = 60;

fn fill(comp: &[u8; 256], seq: &[u8], out: &mut [u8], first: usize, last: usize) {
    let len = seq.len();
    for l in first..last {
        let end = ((l + 1) * LINE).min(len);
        let start = l * LINE;
        let output_start = start + l - first * (LINE + 1);
        for (dst, &src) in out[output_start..output_start + end - start]
            .iter_mut()
            .zip(seq[len - end..len - start].iter().rev())
        {
            *dst = comp[src as usize];
        }
        out[end + l - first * (LINE + 1)] = b'\n';
    }
}

fn threads() -> usize {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map(|p| p.get()).unwrap_or(1))
}

fn flush(out: &mut impl Write, comp: &[u8; 256], seq: &[u8]) -> io::Result<()> {
    let lines = seq.len().div_ceil(LINE);
    let mut buffer = vec![0u8; seq.len() + lines];
    let nt = threads();
    thread::scope(|scope| {
        let mut rest = &mut buffer[..];
        for t in 0..nt {
            let (first, last) = (lines * t / nt, lines * (t + 1) / nt);
            let end = (last * LINE).min(seq.len()) + last;
            let (part, tail) = rest.split_at_mut(end - (first * LINE + first));
            rest = tail;
            scope.spawn(move || fill(comp, seq, part, first, last));
        }
    });
    out.write_all(&buffer)
}

fn main() -> io::Result<()> {
    let mut comp = [0u8; 256];
    for (i, c) in comp.iter_mut().enumerate() {
        *c = i as u8;
    }
    for (&f, &t) in b"ACBDGHKMNSRUTWVYacbdghkmnsrutwvy".iter().zip(b"TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR") {
        comp[f as usize] = t;
    }
    let mut input = Vec::new();
    io::stdin().lock().read_to_end(&mut input)?;
    let stdout = io::stdout();
    let mut out = stdout.lock();
    let mut seq = Vec::with_capacity(input.len());
    let mut started = false;
    for line in input.split(|&b| b == b'\n') {
        if line.first() == Some(&b'>') {
            if started {
                flush(&mut out, &comp, &seq)?;
            }
            started = true;
            seq.clear();
            out.write_all(line)?;
            out.write_all(b"\n")?;
        } else {
            seq.extend_from_slice(line);
        }
    }
    if started {
        flush(&mut out, &comp, &seq)?;
    }
    out.flush()
}
