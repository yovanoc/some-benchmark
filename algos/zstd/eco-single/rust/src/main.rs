//! zstd, écosystème eco-single (SPEC.md, annexe A.16), with the zstd crate (binding of libzstd,
//! built by zstd-sys without worker threads) and its bulk API. One 64-bit LCG generates a text corpus
//! (words and numbers, sentences, lines of about 72 columns), then a binary corpus (32-byte records),
//! of m MiB each. For each corpus: its FNV-1a hash, then for level 1 and level 3 a Compressor (the
//! level's default parameters, checksum on, content size by default) compresses it once, then r
//! times (timed), each time into a frame of its own, kept; the corpus's Decompressor, reused,
//! decompresses the first frame, then the r others (timed), into one preallocated buffer, compared
//! with the corpus after each decompression. The round trip is ok if every output equals the corpus
//! and every frame descriptor declares the checksum and the content size. Arguments: m and r.
//! Standard output: hashes and round trip checks; standard error: libzstd version, sizes, ratios
//! and best throughputs (MB = 10^6 bytes).

use std::time::{Duration, Instant};
use zstd::bulk::{Compressor, Decompressor};

struct Rng(u64);

impl Rng {
    /// Next 31 random bits (64-bit LCG of Knuth's MMIX, high bits).
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        self.0 >> 33
    }
}

const WORDS: [&str; 64] = [
    "the", "of", "and", "to", "in", "a", "is", "that", "for", "it", "as", "was", "with", "be", "by", "on", "not", "he",
    "this", "are", "or", "his", "from", "at", "which", "but", "have", "an", "had", "they", "you", "were", "their", "one",
    "all", "we", "can", "her", "has", "there", "been", "if", "more", "when", "will", "would", "who", "so", "no",
    "compression", "stream", "window", "literal", "sequence", "offset", "entropy", "table", "state", "decoder",
    "encoder", "frame", "block", "Huffman", "checksum",
];

fn text(rng: &mut Rng, size: usize) -> Vec<u8> {
    let mut out = vec![0u8; size];
    let (mut p, mut column, mut left) = (0usize, 0u64, 0u64);
    let mut capital = true;
    let mut digits = [0u8; 12];
    while p < size {
        if left == 0 {
            left = 4 + rng.next() % 16;
            capital = true;
        }
        let r = rng.next();
        let mut w: &[u8] = WORDS[(((r & 63) * ((r >> 6) & 63)) >> 6) as usize].as_bytes();
        let mut n = w.len();
        if (r >> 12) % 16 == 0 {
            let mut v = (r >> 16) % 100000;
            n = 0;
            loop {
                digits[n] = (48 + v % 10) as u8;
                n += 1;
                v /= 10;
                if v == 0 {
                    break;
                }
            }
            digits[..n].reverse();
            w = &digits[..n];
        }
        let mut i = 0;
        while i < n && p < size {
            let mut c = w[i];
            if i == 0 && capital && c >= 97 {
                c -= 32;
            }
            out[p] = c;
            p += 1;
            i += 1;
        }
        capital = false;
        column += n as u64;
        left -= 1;
        if left == 0 && p < size {
            out[p] = 46;
            p += 1;
            column += 1;
        }
        if p < size {
            if column >= 72 {
                out[p] = 10;
                column = 0;
            } else {
                out[p] = 32;
                column += 1;
            }
            p += 1;
        }
    }
    out
}

const TAGS: [&str; 16] = [
    "alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota", "kappa", "lambda", "mu", "nu", "xi",
    "omicron", "pi",
];

/// Writes the n low bytes of v at b[p..], little-endian.
fn put(b: &mut [u8], p: usize, v: u64, n: usize) {
    for i in 0..n {
        b[p + i] = (v >> (8 * i)) as u8;
    }
}

fn binary(rng: &mut Rng, size: usize) -> Vec<u8> {
    let mut out = vec![0u8; size];
    let (mut time, mut value) = (1700000000u64, 1u64 << 31);
    for i in 0..size / 32 {
        let p = i * 32;
        let r = rng.next();
        time = time.wrapping_add(r % 1000);
        value = value.wrapping_add((r >> 10) % 201).wrapping_sub(100);
        put(&mut out, p, i as u64, 4);
        put(&mut out, p + 4, time, 4);
        put(&mut out, p + 8, value, 4);
        put(&mut out, p + 12, ((r >> 18) % 8) * 257, 2);
        put(&mut out, p + 14, 1u64 << ((r >> 21) % 4), 2);
        let tag = TAGS[((r >> 23) % 16) as usize].as_bytes();
        for (k, &c) in tag.iter().enumerate().take(8) {
            out[p + 16 + k] = c;
        }
        if (r >> 27) % 2 == 0 {
            put(&mut out, p + 24, rng.next(), 4);
            put(&mut out, p + 28, rng.next(), 4);
        }
    }
    out
}

fn fnv(b: &[u8]) -> u64 {
    let mut h = 0xCBF29CE484222325u64;
    for &x in b {
        h = (h ^ x as u64).wrapping_mul(0x100000001B3);
    }
    h
}

/// The frame descriptor (5th byte, RFC 8878) declares the checksum (bit 2) and the content size
/// (Frame_Content_Size_flag, bits 7-6, or Single_Segment_flag, bit 5).
fn declares_checksum_and_size(frame: &[u8]) -> bool {
    let d = frame[4];
    d & 0x04 != 0 && (d >> 6 != 0 || d & 0x20 != 0)
}

fn run(name: &str, data: &[u8], runs: usize) {
    let size = data.len();
    println!("{}: {} bytes, fnv {:016x}", name, size, fnv(data));
    let mut d = Decompressor::new().unwrap();
    let mut back: Vec<u8> = Vec::with_capacity(size);
    for level in [1, 3] {
        let mut c = Compressor::new(level).unwrap();
        c.include_checksum(true).unwrap();
        let mut frames: Vec<Vec<u8>> = (0..=runs).map(|_| Vec::with_capacity(zstd::compress_bound(size))).collect();
        let (mut best_c, mut best_d) = (Duration::MAX, Duration::MAX);
        for (k, z) in frames.iter_mut().enumerate() {
            let t0 = Instant::now();
            c.compress_to_buffer(data, z).unwrap();
            if k > 0 {
                best_c = best_c.min(t0.elapsed());
            }
        }
        let mut ok = true;
        for (k, z) in frames.iter().enumerate() {
            let t0 = Instant::now();
            let result = d.decompress_to_buffer(z, &mut back);
            if k > 0 {
                best_d = best_d.min(t0.elapsed());
            }
            ok &= result.is_ok() && back == data && declares_checksum_and_size(z);
        }
        println!("  level {}: round trip {}", level, if ok { "ok" } else { "FAILED" });
        let zn = frames[0].len();
        eprintln!(
            "rust {} level {}: {} -> {} bytes, ratio {:.3}, compress {:.1} MB/s, decompress {:.1} MB/s",
            name,
            level,
            size,
            zn,
            size as f64 / zn as f64,
            size as f64 / best_c.as_secs_f64() / 1e6,
            size as f64 / best_d.as_secs_f64() / 1e6
        );
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mib: usize = args.get(1).map_or(8, |s| s.parse().unwrap());
    let runs: usize = args.get(2).map_or(10, |s| s.parse().unwrap());
    eprintln!("libzstd {}", zstd::zstd_safe::version_number());
    let size = mib * 1048576;
    let mut rng = Rng(0x9E3779B97F4A7C15);
    let t = text(&mut rng, size);
    run("text", &t, runs);
    let b = binary(&mut rng, size);
    run("binary", &b, runs);
}
