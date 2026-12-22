// reverse-complement, opt table (SPEC.md §5.4, annex A.12): the single program's algorithm and
// structure (the whole input read into one buffer, each sequence compacted in place after its
// header line, one COMP lookup per nucleotide read from the end, each sequence written in one
// write), with standard threads in a free split (family 1) and processing overlapped with the
// splitting into lines, which opt allows: once a sequence is complete, a thread fills and writes
// it, with its header, while the main thread compacts the next one; each such thread is joined
// before the next starts, so the output keeps the input's order. The output lines of a sequence
// are split into contiguous runs, one per thread, the calling thread taking the last. At most
// BENCH_CPU threads: T-1 fill a sequence while the main thread compacts the next, T fill the last
// one; with one, everything runs in turn on the main thread.

use std::io::{self, BufRead, Read, Write};
use std::mem;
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

// Writes header, then the reverse complement of seq filled by nt threads, the calling one included.
fn flush(comp: &[u8; 256], header: &[u8], seq: &[u8], nt: usize) -> io::Result<()> {
    let lines = seq.len().div_ceil(LINE);
    let mut buffer = vec![0u8; seq.len() + lines];
    thread::scope(|scope| {
        let mut rest = &mut buffer[..];
        for t in 0..nt {
            let (first, last) = (lines * t / nt, lines * (t + 1) / nt);
            let (part, tail) = rest.split_at_mut((LINE * last).min(seq.len()) + last - first * (LINE + 1));
            rest = tail;
            if t + 1 < nt {
                scope.spawn(move || fill(comp, seq, part, first, last));
            } else {
                fill(comp, seq, part, first, last);
            }
        }
    });
    let mut out = io::stdout().lock();
    out.write_all(header)?;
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
    let comp = &comp;
    let mut input = Vec::new();
    io::stdin().lock().read_to_end(&mut input)?;
    thread::scope(|scope| -> io::Result<()> {
        // rest: the input from the current header line on, its sequence compacted in rest[start..end].
        let mut rest = &mut input[..];
        let mut seq: Option<(usize, usize)> = None;
        let mut writer: Option<thread::ScopedJoinHandle<io::Result<()>>> = None;
        let mut pos = 0;
        while pos < rest.len() {
            let mut line = &rest[pos..];
            let n = line.skip_until(b'\n')?;
            let eol = pos + n - usize::from(rest[pos + n - 1] == b'\n');
            if rest[pos] == b'>' {
                let (done, tail) = mem::take(&mut rest).split_at_mut(pos);
                rest = tail;
                if let Some((start, end)) = seq {
                    if let Some(w) = writer.take() {
                        w.join().unwrap()?;
                    }
                    let (header, seq) = (&done[..start], &done[start..end]);
                    if nt > 1 {
                        writer = Some(scope.spawn(move || flush(comp, header, seq, nt - 1)));
                    } else {
                        flush(comp, header, seq, 1)?;
                    }
                }
                let next = (eol - pos + 1).min(rest.len());
                seq = Some((next, next));
                pos = next;
            } else {
                if let Some((_, end)) = &mut seq {
                    rest.copy_within(pos..eol, *end);
                    *end += eol - pos;
                }
                pos = eol + 1;
            }
        }
        if let Some(w) = writer.take() {
            w.join().unwrap()?;
        }
        if let Some((start, end)) = seq {
            flush(comp, &rest[..start], &rest[start..end], nt)?;
        }
        Ok(())
    })?;
    io::stdout().flush()
}
