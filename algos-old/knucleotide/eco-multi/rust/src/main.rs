// k-nucleotide, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the single-thread algorithm, whose count of each length k is split into
// BENCH_CPU contiguous runs of positions, one thread per run (created then joined for every k),
// each counting into its own hash table; the main thread then adds the tables together.
// (std::collections::HashMap, default hasher).

use std::collections::HashMap;
use std::io::{self, Read, Write};
use std::thread;

fn code(c: u8) -> u64 {
    match c {
        b'A' => 0,
        b'C' => 1,
        b'G' => 2,
        _ => 3,
    }
}

fn count(seq: &[u8], k: usize, first: usize, last: usize, table: &mut HashMap<u64, u32>) {
    for i in first..last {
        let mut key = 0u64;
        for j in 0..k {
            key = key * 4 + code(seq[i + j]);
        }
        *table.entry(key).or_insert(0) += 1;
    }
}

fn threads() -> usize {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map(|p| p.get()).unwrap_or(1))
}

fn table_of(seq: &[u8], k: usize) -> HashMap<u64, u32> {
    let positions = if seq.len() >= k { seq.len() - k + 1 } else { 0 };
    let nt = threads();
    let tables: Vec<HashMap<u64, u32>> = thread::scope(|scope| {
        let handles: Vec<_> = (0..nt)
            .map(|t| {
                scope.spawn(move || {
                    let mut table = HashMap::new();
                    count(seq, k, positions * t / nt, positions * (t + 1) / nt, &mut table);
                    table
                })
            })
            .collect();
        handles.into_iter().map(|h| h.join().unwrap()).collect()
    });
    let mut tables = tables.into_iter();
    let mut table = tables.next().unwrap();
    for other in tables {
        for (key, n) in other {
            *table.entry(key).or_insert(0) += n;
        }
    }
    table
}

fn frequencies(out: &mut impl Write, seq: &[u8], k: usize) -> io::Result<()> {
    let table = table_of(seq, k);
    let mut entries: Vec<(u64, u32)> = table.into_iter().collect();
    entries.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    let total = (seq.len() - k + 1) as f64;
    for (key, n) in entries {
        let text: String = (0..k).map(|j| b"ACGT"[((key >> (2 * (k - 1 - j))) & 3) as usize] as char).collect();
        writeln!(out, "{} {:.3}", text, 100.0 * n as f64 / total)?;
    }
    writeln!(out)
}

fn occurrences(out: &mut impl Write, seq: &[u8], motif: &str) -> io::Result<()> {
    let table = table_of(seq, motif.len());
    let key = motif.bytes().fold(0u64, |key, c| key * 4 + code(c));
    writeln!(out, "{}\t{}", table.get(&key).copied().unwrap_or(0), motif)
}

fn main() -> io::Result<()> {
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
            seq.extend(line.iter().map(|c| c.to_ascii_uppercase()));
        }
    }
    let stdout = io::stdout();
    let mut out = stdout.lock();
    frequencies(&mut out, &seq, 1)?;
    frequencies(&mut out, &seq, 2)?;
    for motif in ["GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"] {
        occurrences(&mut out, &seq, motif)?;
    }
    out.flush()
}
