// regex-redux, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the single-thread algorithm, whose ten tasks (task 0: the five replacements one
// after the other; tasks 1 to 9: the nine variant counts) are split into BENCH_CPU contiguous runs,
// one thread per run, created then joined once; reading and cleaning stay on the main thread.
// (the regex crate of the Rust project, bytes API).


use regex::bytes::Regex;
use std::borrow::Cow;
use std::io::{self, Read, Write};
use std::thread;

const VARIANTS: [&str; 9] = [
    "agggtaaa|tttaccct", "[cgt]gggtaaa|tttaccc[acg]", "a[act]ggtaaa|tttacc[agt]t",
    "ag[act]gtaaa|tttac[agt]ct", "agg[act]taaa|ttta[agt]cct", "aggg[acg]aaa|ttt[cgt]ccct",
    "agggt[cgt]aa|tt[acg]accct", "agggta[cgt]a|t[acg]taccct", "agggtaa[cgt]|[acg]ttaccct",
];
const IUB: [(&str, &str); 5] = [
    ("tHa[Nt]", "<4>"), ("aND|caN|Ha[DS]|WaS", "<3>"), ("a[NSt]|BY", "<2>"),
    ("<[^>]*>", "|"), ("\\|[^|][^|]*\\|", "-"),
];

fn count(pattern: &str, seq: &[u8]) -> usize {
    Regex::new(pattern).unwrap().find_iter(seq).count()
}

fn replace(pattern: &str, replacement: &str, seq: &[u8]) -> Vec<u8> {
    Regex::new(pattern).unwrap().replace_all(seq, replacement.as_bytes()).into_owned()
}

/// Task 0: the five replacements, one after the other; task i (1 to 9): variant i - 1.
fn task(i: usize, seq: &[u8]) -> usize {
    if i == 0 {
        let mut s = Cow::Borrowed(seq);
        for (pattern, replacement) in IUB {
            if let Cow::Owned(next) = Regex::new(pattern).unwrap().replace_all(&s, replacement.as_bytes()) {
                s = Cow::Owned(next);
            }
        }
        s.len()
    } else {
        count(VARIANTS[i - 1], seq)
    }
}

fn threads() -> usize {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map(|p| p.get()).unwrap_or(1))
}

fn main() -> io::Result<()> {
    let mut input = Vec::new();
    io::stdin().lock().read_to_end(&mut input)?;
    let seq = replace(">.*\n|\n", "", &input);
    let nt = threads();
    let mut by_task = vec![0usize; 10];
    thread::scope(|scope| {
        let seq = &seq[..];
        let mut rest = &mut by_task[..];
        for t in 0..nt {
            let (first, last) = (10 * t / nt, 10 * (t + 1) / nt);
            let (part, tail) = rest.split_at_mut(last - first);
            rest = tail;
            scope.spawn(move || {
                for (slot, i) in part.iter_mut().zip(first..last) {
                    *slot = task(i, seq);
                }
            });
        }
    });
    // Same order as the single program: variants 1 to 9, then the replacements.
    let results: Vec<usize> = (1..10).chain(0..1).map(|i| by_task[i]).collect();
    let stdout = io::stdout();
    let mut out = stdout.lock();
    for (i, variant) in VARIANTS.iter().enumerate() {
        writeln!(out, "{} {}", variant, results[i])?;
    }
    writeln!(out, "\n{}\n{}\n{}", input.len(), seq.len(), results[9])?;
    out.flush()
}
