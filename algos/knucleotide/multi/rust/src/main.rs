// k-nucleotide, multi table (SPEC.md, annex A.7): the algorithm of the single table, whose count of
// each length k is split into T = BENCH_CPU contiguous blocks of positions, one standard thread per
// block (std::thread::scope, created then joined for every k), each counting into its own table;
// the main thread then adds the occupied slots of tables 1..T-1, in slot order, into table 0.
// The sequence THREE is read from standard input, each letter converted once to a code 0-3; the
// key of every k-mer is recomputed at each position by a loop of k (key * 4 + code, 64 bits). The
// hash table is the one the annex imposes, written here: open addressing, u64 keys and u32 counts
// in two arrays, capacity 1024 at first, multiplicative hash, linear probing, doubled when more
// than half full. Prints the frequencies of the 1-mers and 2-mers, then for each of 5 motifs its
// count and the number of keys of its table.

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
            // more than half full: double, reinsert every entry in slot order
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

fn code(c: u8) -> u8 {
    match c {
        b'A' | b'a' => 0,
        b'C' | b'c' => 1,
        b'G' | b'g' => 2,
        b'T' | b't' => 3,
        _ => panic!("not a nucleotide: {:?}", c as char),
    }
}

fn count(seq: &[u8], k: usize, first: usize, last: usize, table: &mut Table) {
    for i in first..last {
        let mut key = 0u64;
        for &c in &seq[i..i + k] {
            key = key * 4 + c as u64;
        }
        table.add(key, 1);
    }
}

fn threads() -> usize {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map(|p| p.get()).unwrap_or(1))
}

fn table_of(seq: &[u8], k: usize, nt: usize) -> Table {
    let positions = (seq.len() + 1).saturating_sub(k);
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

fn frequencies(out: &mut impl Write, seq: &[u8], k: usize, nt: usize) -> io::Result<()> {
    let table = table_of(seq, k, nt);
    let mut entries: Vec<(u64, u32)> = table.entries().collect();
    entries.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    let total = (seq.len() + 1).saturating_sub(k) as f64;
    for (key, n) in entries {
        let text: String = (0..k).map(|j| b"ACGT"[((key >> (2 * (k - 1 - j))) & 3) as usize] as char).collect();
        writeln!(out, "{} {:.3}", text, 100.0 * n as f64 / total)?;
    }
    writeln!(out)
}

fn occurrences(out: &mut impl Write, seq: &[u8], motif: &str, nt: usize) -> io::Result<()> {
    let table = table_of(seq, motif.len(), nt);
    let key = motif.bytes().fold(0u64, |key, c| key * 4 + code(c) as u64);
    writeln!(out, "{}\t{}\t{}", table.get(key), motif, table.size)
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
    let nt = threads();
    let seq = read_sequence()?;
    let mut out = io::stdout().lock();
    frequencies(&mut out, &seq, 1, nt)?;
    frequencies(&mut out, &seq, 2, nt)?;
    for motif in ["GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"] {
        occurrences(&mut out, &seq, motif, nt)?;
    }
    out.flush()
}
