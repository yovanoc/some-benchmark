// k-nucleotide, eco-single table (SPEC.md, annex A.7), one thread: the sequence THREE is read from
// standard input, each letter converted once to a code 0-3. For each length k, the key of every
// k-mer is recomputed at each position by a loop of k (key * 4 + code, 64 bits) and counted in the
// standard hash table of the language, std::collections::HashMap with its default hasher. Prints
// the frequencies of the 1-mers and 2-mers, then for each of 5 motifs its count and the number of
// keys of its table.

use std::collections::HashMap;
use std::io::{self, Read, Write};

fn code(c: u8) -> u8 {
    match c {
        b'A' | b'a' => 0,
        b'C' | b'c' => 1,
        b'G' | b'g' => 2,
        b'T' | b't' => 3,
        _ => panic!("not a nucleotide: {:?}", c as char),
    }
}

fn count(seq: &[u8], k: usize, first: usize, last: usize, table: &mut HashMap<u64, u32>) {
    for i in first..last {
        let mut key = 0u64;
        for &c in &seq[i..i + k] {
            key = key * 4 + c as u64;
        }
        *table.entry(key).or_insert(0) += 1;
    }
}

fn table_of(seq: &[u8], k: usize) -> HashMap<u64, u32> {
    let mut table = HashMap::new();
    count(seq, k, 0, (seq.len() + 1).saturating_sub(k), &mut table);
    table
}

fn frequencies(out: &mut impl Write, seq: &[u8], k: usize) -> io::Result<()> {
    let table = table_of(seq, k);
    let mut entries: Vec<(u64, u32)> = table.into_iter().collect();
    entries.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    let total = (seq.len() + 1).saturating_sub(k) as f64;
    for (key, n) in entries {
        let text: String = (0..k).map(|j| b"ACGT"[((key >> (2 * (k - 1 - j))) & 3) as usize] as char).collect();
        writeln!(out, "{} {:.3}", text, 100.0 * n as f64 / total)?;
    }
    writeln!(out)
}

fn occurrences(out: &mut impl Write, seq: &[u8], motif: &str) -> io::Result<()> {
    let table = table_of(seq, motif.len());
    let key = motif.bytes().fold(0u64, |key, c| key * 4 + code(c) as u64);
    writeln!(out, "{}\t{}\t{}", table.get(&key).copied().unwrap_or(0), motif, table.len())
}

/// The lines after the one that starts with ">THREE", up to the next '>' line, as codes 0-3.
fn read_sequence() -> io::Result<Vec<u8>> {
    let mut input = Vec::new();
    io::stdin().lock().read_to_end(&mut input)?;
    let mut seq = Vec::with_capacity(input.len());
    let mut inside = false;
    for line in input.split(|&b| b == b'\n') {
        if line.first() == Some(&b'>') {
            if inside {
                break;
            }
            inside = line.starts_with(b">THREE");
        } else if inside {
            seq.extend(line.iter().map(|&c| code(c)));
        }
    }
    Ok(seq)
}

fn main() -> io::Result<()> {
    let seq = read_sequence()?;
    let mut out = io::stdout().lock();
    frequencies(&mut out, &seq, 1)?;
    frequencies(&mut out, &seq, 2)?;
    for motif in ["GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"] {
        occurrences(&mut out, &seq, motif)?;
    }
    out.flush()
}
