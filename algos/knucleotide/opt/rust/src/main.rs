// k-nucleotide, opt table (SPEC.md, section 5.4 and annex A.7): the algorithm and the hash table of
// the single table, with two families of section 5.4.
// - Family 1, standard threads with a free split: the positions of each of the 7 tables (the
//   frequencies of k = 1 and 2, then the 5 motifs) are cut into BENCH_CPU contiguous blocks, each
//   counted into its own table. BENCH_CPU threads take the 7 x BENCH_CPU blocks one by one from an
//   atomic counter, the largest k first. The thread that finishes the last block of a table adds
//   the occupied slots of its blocks 1..BENCH_CPU-1, in slot order, into block 0 (as the multi
//   table does) and writes its lines into its own buffer, while the other threads go on counting;
//   the buffers are printed in order at the end.
// - Families 2 and 6: the counting loop is generic over k, a constant at compilation, so that the
//   compiler specializes the loop of k of each table.
// The sequence THREE is read from standard input, each letter converted once to a code 0-3; the
// key of every k-mer is recomputed at each position by a loop of k (key * 4 + code, 64 bits). The
// hash table is the one the annex imposes, written here: open addressing, u64 keys and u32 counts
// in two arrays, capacity 1024 at first, multiplicative hash, linear probing, doubled when more
// than half full.

use std::io::{self, Read, Write};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Mutex;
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

fn count_k<const K: usize>(seq: &[u8], first: usize, last: usize, table: &mut Table) {
    for i in first..last {
        let mut key = 0u64;
        for &c in &seq[i..i + K] {
            key = key * 4 + c as u64;
        }
        table.add(key, 1);
    }
}

fn count(seq: &[u8], k: usize, first: usize, last: usize, table: &mut Table) {
    match k {
        1 => count_k::<1>(seq, first, last, table),
        2 => count_k::<2>(seq, first, last, table),
        3 => count_k::<3>(seq, first, last, table),
        4 => count_k::<4>(seq, first, last, table),
        6 => count_k::<6>(seq, first, last, table),
        12 => count_k::<12>(seq, first, last, table),
        18 => count_k::<18>(seq, first, last, table),
        _ => unreachable!("no table of length {k}"),
    }
}

fn frequencies(out: &mut impl Write, table: &Table, len: usize, k: usize) -> io::Result<()> {
    let mut entries: Vec<(u64, u32)> = table.entries().collect();
    entries.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    let total = (len + 1).saturating_sub(k) as f64;
    for (key, n) in entries {
        let text: String = (0..k).map(|j| b"ACGT"[((key >> (2 * (k - 1 - j))) & 3) as usize] as char).collect();
        writeln!(out, "{} {:.3}", text, 100.0 * n as f64 / total)?;
    }
    writeln!(out)
}

fn occurrences(out: &mut impl Write, table: &Table, motif: &str) -> io::Result<()> {
    let key = motif.bytes().fold(0u64, |key, c| key * 4 + code(c) as u64);
    writeln!(out, "{}\t{}\t{}", table.get(key), motif, table.size)
}

fn threads() -> usize {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map(|p| p.get()).unwrap_or(1))
}

/// The 7 tables in output order, with their length k.
const MOTIFS: [&str; 5] = ["GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"];
const TASK_K: [usize; 7] = [1, 2, 3, 4, 6, 12, 18];

/// The lines of the 7 tables, in output order.
fn run(seq: &[u8], nt: usize) -> Vec<Vec<u8>> {
    // Block b of table task is blocks[task * nt + b], until the last block of the table merges them.
    let blocks: Vec<Mutex<Option<Table>>> = (0..7 * nt).map(|_| Mutex::new(None)).collect();
    let left: Vec<AtomicUsize> = (0..7).map(|_| AtomicUsize::new(nt)).collect();
    let texts: Vec<Mutex<Vec<u8>>> = (0..7).map(|_| Mutex::new(Vec::new())).collect();
    let next = AtomicUsize::new(0);
    thread::scope(|scope| {
        for _ in 0..nt {
            scope.spawn(|| loop {
                let n = next.fetch_add(1, Ordering::Relaxed);
                if n >= 7 * nt {
                    break;
                }
                let (task, b) = (6 - n / nt, n % nt);
                let k = TASK_K[task];
                let positions = (seq.len() + 1).saturating_sub(k);
                let mut table = Table::new(10);
                count(seq, k, positions * b / nt, positions * (b + 1) / nt, &mut table);
                *blocks[task * nt + b].lock().unwrap() = Some(table);
                // AcqRel: the thread of the last block sees the tables stored by the others.
                if left[task].fetch_sub(1, Ordering::AcqRel) > 1 {
                    continue;
                }
                let take = |b: usize| blocks[task * nt + b].lock().unwrap().take().unwrap();
                let mut table = take(0);
                for b in 1..nt {
                    for (key, n) in take(b).entries() {
                        table.add(key, n);
                    }
                }
                let out = &mut *texts[task].lock().unwrap();
                if task < 2 {
                    frequencies(out, &table, seq.len(), k).unwrap();
                } else {
                    occurrences(out, &table, MOTIFS[task - 2]).unwrap();
                }
            });
        }
    });
    texts.into_iter().map(|t| t.into_inner().unwrap()).collect()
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
    for text in run(&seq, nt) {
        out.write_all(&text)?;
    }
    out.flush()
}
