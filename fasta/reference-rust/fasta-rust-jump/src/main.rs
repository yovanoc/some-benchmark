// Benchmarks Game fasta, multithreaded without any sequential section: a port to Rust of the
// Tenor program examples/fasta/src-threads-jump, same algorithm (not a Benchmarks Game program).
//
// The random sequences are cut into blocks of 16384 lines and each block computes the generator
// state at its start by an exact jump-ahead (the generator is an affine map modulo IM, so n steps
// are one affine map, composed by squaring). Inside a block: 12-lane LCG with the 12-step jump and
// a selection table (one load per nucleotide). Worker threads (BENCH_CPU, else the available
// processors) take the blocks in turn; only the output is ordered: a block is written after the
// previous one, and its writer wakes only the worker of the next block.

use std::fs::File;
use std::io::Write;
use std::os::fd::AsFd;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Condvar, Mutex};

const IM: u32 = 139968;
const IA: u32 = 3877;
const IC: u32 = 29573;
// Exact 12-step jump-ahead constants: s_{k+12} = (s_k * A12 + C12) % IM (< 2^32 before the %).
const A12: u32 = 2449;
const C12: u32 = 133476;
// Modular inverse of IA mod IM: 3877 * 80941 = 1 (mod 139968).
const INV_IA: u32 = 80941;
const LINE: usize = 60;
const BLOCK_LINES: usize = 16384;
const BLOCK: usize = BLOCK_LINES * LINE;
const REPEAT_TILES: usize = 16;

const ALU: &[u8] = b"GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGG\
GAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGA\
CCAGCCTGGCCAACATGGTGAAACCCCGTCTCTACTAAAAAT\
ACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCA\
GCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAACCCGGG\
AGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCC\
AGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA";

/// Previous LCG state: inverse of s -> (s * IA + IC) % IM.
fn prev_seed(s: u32) -> u32 {
    (((s as u64 + (IM - IC) as u64) * INV_IA as u64) % IM as u64) as u32
}

/// The generator state n steps after s: the affine map s -> (IA * s + IC) % IM applied n times.
fn jump(s: u32, n: u64) -> u32 {
    let m = IM as u64;
    let (mut a, mut c) = (1u64, 0u64); // result map s -> (a * s + c) % IM, identity at first
    let (mut ba, mut bc) = (IA as u64, IC as u64); // the map applied 2^k times
    let mut left = n;
    while left > 0 {
        if left & 1 == 1 {
            a = ba * a % m;
            c = (ba * c + bc) % m;
        }
        bc = (ba * bc + bc) % m;
        ba = ba * ba % m;
        left >>= 1;
    }
    ((a * s as u64 + c) % m) as u32
}

/// Nucleotide selected for each generator output r: the first symbol whose cumulative
/// probability exceeds r / IM (the last symbol if none does).
fn selection_table(symbols: &[u8], probabilities: &[f64]) -> Vec<u8> {
    let mut table = vec![0u8; IM as usize];
    let mut sum = probabilities[0];
    let mut j = 0;
    for (i, slot) in table.iter_mut().enumerate() {
        let r = i as f64 / IM as f64;
        while j + 1 < symbols.len() && r >= sum {
            j += 1;
            sum += probabilities[j];
        }
        *slot = symbols[j];
    }
    table
}

/// The ALU sequence repeated over count nucleotides, in lines of 60.
fn repeat(mut out: &File, header: &[u8], count: usize) {
    out.write_all(header).unwrap();
    let len = ALU.len();
    // One period of the formatted text: len lines of 60 nucleotides cover len * 60 nucleotides.
    let period_bytes = len * (LINE + 1);
    let mut tiled = Vec::with_capacity(period_bytes * REPEAT_TILES);
    for line in 0..len {
        for c in 0..LINE {
            tiled.push(ALU[(line * LINE + c) % len]);
        }
        tiled.push(b'\n');
    }
    for _ in 1..REPEAT_TILES {
        tiled.extend_from_within(0..period_bytes);
    }
    let periods = count / (len * LINE);
    for _ in 0..periods / REPEAT_TILES {
        out.write_all(&tiled).unwrap();
    }
    let rem_periods = periods % REPEAT_TILES;
    out.write_all(&tiled[..rem_periods * period_bytes]).unwrap();
    let rest = count - periods * len * LINE;
    out.write_all(&tiled[..rest + rest / LINE]).unwrap();
    if rest % LINE != 0 {
        out.write_all(b"\n").unwrap();
    }
}

/// Fills lines of 60 nucleotides (each followed by its newline, already in place) that follow
/// state s: 12 independent lanes, each advanced by the 12-step jump.
fn fill_lines(buffer: &mut [u8], s: u32, table: &[u8]) {
    let table: &[u8; IM as usize] = table.try_into().unwrap();
    let mut lanes = [0u32; 12];
    lanes[11] = s;
    for j in (0..11).rev() {
        lanes[j] = prev_seed(lanes[j + 1]);
    }
    for line in buffer.chunks_exact_mut(LINE + 1) {
        for group in line[..LINE].chunks_exact_mut(12) {
            for (lane, out) in lanes.iter_mut().zip(group.iter_mut()) {
                *lane = (*lane * A12 + C12) % IM;
                *out = table[*lane as usize];
            }
        }
    }
}

/// One worker's turn: the output order of the blocks of one sequence.
struct Turn {
    next: AtomicUsize,
    signals: Vec<(Mutex<()>, Condvar)>,
}

/// Writes count nucleotides drawn from table, after generator state seed, with threads workers.
fn random(mut out: &File, header: &[u8], seed: u32, count: usize, table: &[u8], threads: usize) {
    out.write_all(header).unwrap();
    let blocks = count.div_ceil(BLOCK);
    let n = threads.min(blocks);
    if n == 0 {
        return;
    }
    let turn = Turn {
        next: AtomicUsize::new(0),
        signals: (0..n).map(|_| (Mutex::new(()), Condvar::new())).collect(),
    };
    std::thread::scope(|scope| {
        for first in 0..n {
            let turn = &turn;
            scope.spawn(move || {
                let mut out = out;
                let mut buffer = vec![b'\n'; BLOCK_LINES * (LINE + 1)];
                for b in (first..blocks).step_by(n) {
                    let start = b * BLOCK;
                    let len = (count - start).min(BLOCK);
                    let s = jump(seed, start as u64);
                    let lines = len / LINE;
                    let mut bytes = lines * (LINE + 1);
                    fill_lines(&mut buffer[..bytes], s, table);
                    let rem = len - lines * LINE;
                    if rem > 0 {
                        // Last block only: the final partial line, one step at a time.
                        let mut t = jump(s, (lines * LINE) as u64);
                        for i in 0..rem {
                            t = (t * IA + IC) % IM;
                            buffer[bytes + i] = table[t as usize];
                        }
                        buffer[bytes + rem] = b'\n';
                        bytes += rem + 1;
                    }
                    let (lock, signal) = &turn.signals[first];
                    let mut guard = lock.lock().unwrap();
                    while turn.next.load(Ordering::Acquire) != b {
                        guard = signal.wait(guard).unwrap();
                    }
                    drop(guard);
                    // Only the worker of block b gets here while next == b.
                    out.write_all(&buffer[..bytes]).unwrap();
                    let (lock, signal) = &turn.signals[(b + 1) % n];
                    let _guard = lock.lock().unwrap();
                    turn.next.store(b + 1, Ordering::Release);
                    signal.notify_one();
                }
            });
        }
    });
}

/// BENCH_CPU (benchmark harness) when it holds a positive number, else the available processors.
fn bench_cpu() -> usize {
    std::env::var("BENCH_CPU").ok()
        .and_then(|v| v.trim().parse::<usize>().ok())
        .filter(|&n| n > 0)
        .unwrap_or_else(|| std::thread::available_parallelism().map_or(1, |n| n.get()))
}

fn main() {
    let n = std::env::args().nth(1).and_then(|s| s.parse::<usize>().ok()).unwrap_or(1000);
    let threads = bench_cpu();
    let out = File::from(std::io::stdout().as_fd().try_clone_to_owned().unwrap());
    repeat(&out, b">ONE Homo sapiens alu\n", n * 2);
    let iub = selection_table(b"acgtBDHKMNRSVWY",
        &[0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02]);
    let mut seed = 42;
    random(&out, b">TWO IUB ambiguity codes\n", seed, n * 3, &iub, threads);
    seed = jump(seed, (n * 3) as u64);
    let homo = selection_table(b"acgt", &[0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008]);
    random(&out, b">THREE Homo sapiens frequency\n", seed, n * 5, &homo, threads);
}
