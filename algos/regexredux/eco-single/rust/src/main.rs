// regexredux, écosystème, eco-single (SPEC.md, annex A.11), with the regex crate (bytes API,
// default options), each pattern compiled where it is used: the whole standard input is read, the
// headers and newlines removed (">.*\n|\n" replaced by nothing), then the ten tasks run one after
// the other on that sequence: tasks 1 to 9 count the non-overlapping matches of the nine variants,
// task 0 applies the five IUB replacements one after the other and keeps the final length. One
// thread.

use regex::bytes::Regex;
use std::borrow::Cow;
use std::io::{self, Read, Write};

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

fn replace<'a>(pattern: &str, replacement: &str, seq: &'a [u8]) -> Cow<'a, [u8]> {
    Regex::new(pattern).unwrap().replace_all(seq, replacement.as_bytes())
}

/// Task 0: the length after the five IUB replacements; task i (1 to 9): the matches of variant i - 1.
fn task0(seq: Vec<u8>) -> usize {
    let mut s = seq;
    for (pattern, replacement) in IUB {
        if let Cow::Owned(replaced) = replace(pattern, replacement, &s) {
            s = replaced;
        }
    }
    s.len()
}

fn main() -> io::Result<()> {
    let mut input = Vec::new();
    io::stdin().lock().read_to_end(&mut input)?;
    let input_len = input.len();
    let seq = replace(">.*\n|\n", "", &input).into_owned();
    drop(input);
    let seq_len = seq.len();
    let mut results = [0; 10];
    for i in 1..10 {
        results[i] = count(VARIANTS[i - 1], &seq);
    }
    results[0] = task0(seq);
    let mut out = io::stdout().lock();
    for (variant, result) in VARIANTS.iter().zip(&results[1..]) {
        writeln!(out, "{} {}", variant, result)?;
    }
    writeln!(out, "\n{}\n{}\n{}", input_len, seq_len, results[0])?;
    out.flush()
}
