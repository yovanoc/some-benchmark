// k-nucleotide, optimized table (see SPEC.md, section 5.4): the plain algorithm of the single-thread table
// (single/README.md) on standard threads with a free split. The positions of each of the 7 tasks
// (2 frequency tables, 5 motifs) are cut into BENCH_CPU blocks, each counted into its own table;
// all 7 x BENCH_CPU blocks are taken one by one from an atomic counter, the largest k first. Then
// the 7 tasks are taken one by one, the largest k first: each adds its block tables into a
// complete table and writes its lines into its own buffer, printed in order.
// The hash table is the one single/README.md imposes, written here: open addressing, u64 keys and u32 counts in two
// arrays, power-of-two capacity (1024 at first), multiplicative hash, linear probing, doubled
// when more than half full.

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

fn frequencies(out: &mut impl Write, table: &Table, len: usize, k: usize) -> io::Result<()> {
    let mut entries: Vec<(u64, u32)> = table.entries().collect();
    entries.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    let total = (len - k + 1) as f64;
    for (key, n) in entries {
        let text: String = (0..k).map(|j| b"ACGT"[((key >> (2 * (k - 1 - j))) & 3) as usize] as char).collect();
        writeln!(out, "{} {:.3}", text, 100.0 * n as f64 / total)?;
    }
    writeln!(out)
}

fn occurrences(out: &mut impl Write, table: &Table, motif: &str) -> io::Result<()> {
    let key = motif.bytes().fold(0u64, |key, c| key * 4 + code(c));
    writeln!(out, "{}\t{}", table.get(key), motif)
}

fn threads() -> usize {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map(|p| p.get()).unwrap_or(1))
}

/// The 7 tasks in output order, with their length k; taken from the largest k down.
const MOTIFS: [&str; 5] = ["GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"];
const TASK_K: [usize; 7] = [1, 2, 3, 4, 6, 12, 18];

fn run(seq: &[u8]) -> Vec<Vec<u8>> {
    let nt = threads();
    // Blocks: task * nt + b, filled by whoever counts it, taken back once by its task.
    let blocks: Vec<Mutex<Option<Table>>> = (0..7 * nt).map(|_| Mutex::new(None)).collect();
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
                let positions = if seq.len() >= k { seq.len() - k + 1 } else { 0 };
                let mut table = Table::new(10);
                count(seq, k, positions * b / nt, positions * (b + 1) / nt, &mut table);
                *blocks[task * nt + b].lock().unwrap() = Some(table);
            });
        }
    });
    let texts: Vec<Mutex<Vec<u8>>> = (0..7).map(|_| Mutex::new(Vec::new())).collect();
    let next = AtomicUsize::new(0);
    thread::scope(|scope| {
        for _ in 0..nt.min(7) {
            scope.spawn(|| loop {
                let n = next.fetch_add(1, Ordering::Relaxed);
                if n >= 7 {
                    break;
                }
                let task = 6 - n;
                let take = |b: usize| blocks[task * nt + b].lock().unwrap().take().unwrap();
                let mut table = take(0);
                for b in 1..nt {
                    for (key, n) in take(b).entries() {
                        table.add(key, n);
                    }
                }
                let mut out = Vec::new();
                if task < 2 {
                    frequencies(&mut out, &table, seq.len(), TASK_K[task]).unwrap();
                } else {
                    occurrences(&mut out, &table, MOTIFS[task - 2]).unwrap();
                }
                *texts[task].lock().unwrap() = out;
            });
        }
    });
    texts.into_iter().map(|t| t.into_inner().unwrap()).collect()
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
    for text in run(&seq) {
        out.write_all(&text)?;
    }
    out.flush()
}
