// reverse-complement, single table (SPEC.md, annex A.12): the whole standard input read into one
// buffer, then taken line by line. A header line is written as is; the lines of a sequence are
// compacted in place in that buffer, end to end without their newlines, right after their header
// line. At the next header and at the end, the sequence is complemented through the 256-entry COMP
// table, one lookup per nucleotide read from its end, into an output buffer of lines of 60, written
// in one write. One thread.

use std::io::{self, BufRead, Read, Write};

const LINE: usize = 60;

// Output lines first..last of the reverse complement of seq.
fn fill(comp: &[u8; 256], seq: &[u8], out: &mut [u8], first: usize, last: usize) {
    let len = seq.len();
    for l in first..last {
        let end = (LINE * (l + 1)).min(len);
        for i in LINE * l..end {
            out[i + l] = comp[seq[len - 1 - i] as usize];
        }
        out[end + l] = b'\n';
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
                flush(&mut out, &comp, &input[start..end])?;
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
        flush(&mut out, &comp, &input[start..end])?;
    }
    out.flush()
}
