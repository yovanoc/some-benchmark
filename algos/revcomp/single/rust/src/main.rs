// reverse-complement, single-threaded, the plain algorithm of the single-thread table (see
// single/README.md): the whole standard input read into memory, each sequence gathered without its
// newlines, then complemented one byte at a time through a 256-entry table, from the end, into an
// output buffer of lines of 60, written with one write_all.

use std::io::{self, Read, Write};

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

fn flush(out: &mut impl Write, comp: &[u8; 256], seq: &[u8]) -> io::Result<()> {
    let lines = seq.len().div_ceil(LINE);
    let mut buffer = vec![0u8; seq.len() + lines];
    fill(comp, seq, &mut buffer, 0, lines);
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
