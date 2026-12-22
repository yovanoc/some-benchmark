// k-nucleotide, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the single-thread algorithm, whose count of each length k is split into
// BENCH_CPU contiguous runs of positions, one thread per run (created then joined for every k),
// each counting into its own hash table; the main thread then adds the tables together.
// The hash table is the one single/README.md imposes, written here: open addressing, u64 keys and u32 counts in two
// arrays, power-of-two capacity (1024 at first), multiplicative hash, linear probing, doubled
// when more than half full.

use std::io::{self, Read, Write};
use std::thread;

/// A slot is empty when its count is 0: every key held has been counted at least once.
struct Table {
    keys: Vec<u64>,
    counts: Vec<u32>,
    bits: u32,
    size: usize,
}

impl Table {
    fn new(bits: u32) -> Table {
        Table { keys: vec![0; 1 << bits], counts: vec![0; 1 << bits], bits, size: 0 }
    }

    fn slot(&self, key: u64) -> usize {
        (key.wrapping_mul(0x9E3779B97F4A7C15) >> (64 - self.bits)) as usize
    }

    fn add(&mut self, key: u64, n: u32) {
        let mask = self.counts.len() - 1;
        let mut i = self.slot(key);
        while self.counts[i] != 0 {
            if self.keys[i] == key {
                self.counts[i] += n;
                return;
            }
            i = (i + 1) & mask;
        }
        self.keys[i] = key;
        self.counts[i] = n;
        self.size += 1;
        if self.size * 2 > mask + 1 {
            // more than half full: double, reinsert every entry
            let old = std::mem::replace(self, Table::new(self.bits + 1));
            for (key, n) in old.entries() {
                self.add(key, n);
            }
        }
    }

    fn get(&self, key: u64) -> u32 {
        let mask = self.counts.len() - 1;
        let mut i = self.slot(key);
        while self.counts[i] != 0 {
            if self.keys[i] == key {
                return self.counts[i];
            }
            i = (i + 1) & mask;
        }
        0
    }

    fn entries(&self) -> impl Iterator<Item = (u64, u32)> + '_ {
        self.keys.iter().zip(&self.counts).filter(|(_, &n)| n != 0).map(|(&key, &n)| (key, n))
    }
}

fn code(c: u8) -> u64 {
    match c {
        b'A' => 0,
        b'C' => 1,
        b'G' => 2,
        _ => 3,
    }
}

fn count(seq: &[u8], k: usize, first: usize, last: usize, table: &mut Table) {
    for i in first..last {
        let mut key = 0u64;
        for j in 0..k {
            key = key * 4 + code(seq[i + j]);
        }
        table.add(key, 1);
    }
}

fn threads() -> usize {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map(|p| p.get()).unwrap_or(1))
}

fn table_of(seq: &[u8], k: usize) -> Table {
    let positions = if seq.len() >= k { seq.len() - k + 1 } else { 0 };
    let nt = threads();
    let tables: Vec<Table> = thread::scope(|scope| {
        let handles: Vec<_> = (0..nt)
            .map(|t| {
                scope.spawn(move || {
                    let mut table = Table::new(10);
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
        for (key, n) in other.entries() {
            table.add(key, n);
        }
    }
    table
}

fn frequencies(out: &mut impl Write, seq: &[u8], k: usize) -> io::Result<()> {
    let table = table_of(seq, k);
    let mut entries: Vec<(u64, u32)> = table.entries().collect();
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
    writeln!(out, "{}\t{}", table.get(key), motif)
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
