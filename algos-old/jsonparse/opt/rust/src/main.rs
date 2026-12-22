// jsonparse, optimized table (see SPEC.md, section 5.4): the single-thread algorithm (single/README.md), with
// the 10 parse-and-walk rounds taken one by one from an atomic counter by BENCH_CPU scoped
// std::threads (at most 10); each round parses its own tree (Box per node), walks it and drops it;
// the totals of round 9 are printed.
use std::io::Write;
use std::sync::atomic::{AtomicUsize, Ordering};

// ---- Writing the document ----

struct Gen {
    state: u64,
}

impl Gen {
    fn next(&mut self) -> u64 {
        self.state = self.state.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        self.state >> 33
    }
}

/// A JSON string: quotes, \" \\ and control characters escaped.
fn put_str(b: &mut Vec<u8>, s: &str) {
    b.push(b'"');
    for &c in s.as_bytes() {
        match c {
            b'"' => b.extend_from_slice(b"\\\""),
            b'\\' => b.extend_from_slice(b"\\\\"),
            b'\n' => b.extend_from_slice(b"\\n"),
            b'\r' => b.extend_from_slice(b"\\r"),
            b'\t' => b.extend_from_slice(b"\\t"),
            c if c < 0x20 => write!(b, "\\u{:04x}", c).unwrap(),
            c => b.push(c),
        }
    }
    b.push(b'"');
}

fn record(b: &mut Vec<u8>, g: &mut Gen, i: u64) {
    write!(b, "{{\"active\":{}", g.next() % 2 == 0).unwrap();
    write!(b, ",\"big\":{}", (g.next() % 1000000007) as i64 * 1000).unwrap();
    write!(b, ",\"id\":{}", i as i64).unwrap();
    b.extend_from_slice(b",\"name\":");
    put_str(b, &format!("user-{}", g.next() % 1000000));
    write!(b, ",\"nested\":{{\"depth\":{{\"value\":{}}}}}", (i % 1000) as i64).unwrap();
    b.extend_from_slice(b",\"note\":");
    if i % 16 == 0 {
        put_str(b, "line\n\"quoted\"\\end");
    } else {
        put_str(b, &format!("note {}", i));
    }
    b.extend_from_slice(b",\"scores\":[");
    for k in 0..4 {
        if k > 0 {
            b.push(b',');
        }
        // Display of f64: the shortest form, here an exact quarter without trailing zeros.
        write!(b, "{}", (2 * (g.next() % 200000) + 1) as f64 / 4.0).unwrap();
    }
    b.extend_from_slice(b"],\"tags\":[");
    let count = g.next() % 4;
    for k in 0..count {
        if k > 0 {
            b.push(b',');
        }
        put_str(b, &format!("t{}", g.next() % 50));
    }
    b.extend_from_slice(b"]}");
}

fn build(n: u64) -> Vec<u8> {
    let mut g = Gen { state: 42 };
    let mut b = Vec::new();
    write!(b, "{{\"count\":{},\"records\":[", n as i64).unwrap();
    for i in 0..n {
        if i > 0 {
            b.push(b',');
        }
        record(&mut b, &mut g, i);
    }
    b.extend_from_slice(b"]}");
    b
}

// ---- The tree and its parser ----

enum Node {
    Object(Vec<(Vec<u8>, Box<Node>)>), // members in text order
    Array(Vec<Box<Node>>),
    String(Vec<u8>), // decoded UTF-8
    Integer(i64),
    Real(f64),
    True,
    False,
    Null,
}

struct Parser<'a> {
    s: &'a [u8],
    i: usize,
}

impl<'a> Parser<'a> {
    fn peek(&self) -> u8 {
        *self.s.get(self.i).unwrap_or(&0)
    }

    fn ws(&mut self) {
        while matches!(self.peek(), b' ' | b'\t' | b'\n' | b'\r') {
            self.i += 1;
        }
    }

    fn expect(&mut self, c: u8) {
        if self.peek() != c {
            panic!("invalid JSON at byte {}", self.i);
        }
        self.i += 1;
    }

    fn hex4(&mut self) -> u32 {
        let mut v = 0;
        for _ in 0..4 {
            let d = (self.peek() as char).to_digit(16).unwrap_or_else(|| panic!("invalid JSON at byte {}", self.i));
            v = v << 4 | d;
            self.i += 1;
        }
        v
    }

    /// Decodes the string after its opening quote into a new buffer; ends after the closing quote.
    fn string(&mut self) -> Vec<u8> {
        let mut end = self.i;
        while self.s[end] != b'"' {
            end += if self.s[end] == b'\\' { 2 } else { 1 };
        }
        let mut out = Vec::with_capacity(end - self.i); // decoded never longer than raw
        while self.s[self.i] != b'"' {
            let c = self.s[self.i];
            self.i += 1;
            if c != b'\\' {
                out.push(c);
                continue;
            }
            let e = self.s[self.i];
            self.i += 1;
            match e {
                b'"' | b'\\' | b'/' => out.push(e),
                b'b' => out.push(8),
                b'f' => out.push(12),
                b'n' => out.push(b'\n'),
                b'r' => out.push(b'\r'),
                b't' => out.push(b'\t'),
                b'u' => {
                    let mut c = self.hex4();
                    if (0xD800..0xDC00).contains(&c) && self.s[self.i..].starts_with(b"\\u") {
                        let save = self.i;
                        self.i += 2;
                        let lo = self.hex4();
                        if (0xDC00..0xE000).contains(&lo) {
                            c = 0x10000 + ((c - 0xD800) << 10) + (lo - 0xDC00);
                        } else {
                            self.i = save;
                        }
                    }
                    let ch = char::from_u32(c).unwrap_or('\u{FFFD}'); // lone surrogate
                    out.extend_from_slice(ch.encode_utf8(&mut [0; 4]).as_bytes());
                }
                _ => panic!("invalid JSON at byte {}", self.i),
            }
        }
        self.i += 1;
        out
    }

    fn literal(&mut self, word: &[u8], n: Node) -> Box<Node> {
        if !self.s[self.i..].starts_with(word) {
            panic!("invalid JSON at byte {}", self.i);
        }
        self.i += word.len();
        Box::new(n)
    }

    fn value(&mut self) -> Box<Node> {
        self.ws();
        match self.peek() {
            b'{' => {
                self.i += 1;
                let mut members = Vec::new();
                self.ws();
                if self.peek() == b'}' {
                    self.i += 1;
                    return Box::new(Node::Object(members));
                }
                loop {
                    self.ws();
                    self.expect(b'"');
                    let key = self.string();
                    self.ws();
                    self.expect(b':');
                    let v = self.value();
                    members.push((key, v));
                    self.ws();
                    if self.peek() == b',' {
                        self.i += 1;
                        continue;
                    }
                    self.expect(b'}');
                    return Box::new(Node::Object(members));
                }
            }
            b'[' => {
                self.i += 1;
                let mut items = Vec::new();
                self.ws();
                if self.peek() == b']' {
                    self.i += 1;
                    return Box::new(Node::Array(items));
                }
                loop {
                    items.push(self.value());
                    self.ws();
                    if self.peek() == b',' {
                        self.i += 1;
                        continue;
                    }
                    self.expect(b']');
                    return Box::new(Node::Array(items));
                }
            }
            b'"' => {
                self.i += 1;
                Box::new(Node::String(self.string()))
            }
            b't' => self.literal(b"true", Node::True),
            b'f' => self.literal(b"false", Node::False),
            b'n' => self.literal(b"null", Node::Null),
            _ => {
                let start = self.i;
                let neg = self.peek() == b'-';
                if neg {
                    self.i += 1;
                }
                if !self.peek().is_ascii_digit() {
                    panic!("invalid JSON at byte {}", self.i);
                }
                let mut v: u64 = 0;
                while self.peek().is_ascii_digit() {
                    // shortcut: no overflow check, the document stays far below 2^63
                    v = v.wrapping_mul(10).wrapping_add((self.peek() - b'0') as u64);
                    self.i += 1;
                }
                if matches!(self.peek(), b'.' | b'e' | b'E') {
                    while matches!(self.peek(), b'0'..=b'9' | b'.' | b'e' | b'E' | b'+' | b'-') {
                        self.i += 1;
                    }
                    let t = std::str::from_utf8(&self.s[start..self.i]).unwrap();
                    return Box::new(Node::Real(t.parse().unwrap_or_else(|_| panic!("invalid JSON at byte {}", start))));
                }
                Box::new(Node::Integer(if neg { 0i64.wrapping_sub(v as i64) } else { v as i64 }))
            }
        }
    }
}

fn parse(text: &[u8]) -> Box<Node> {
    let mut p = Parser { s: text, i: 0 };
    let root = p.value();
    p.ws();
    if p.i != text.len() {
        panic!("invalid JSON at byte {}", p.i);
    }
    root
}

// ---- The walk ----

#[derive(Default, Clone, Copy)]
struct Walk {
    objects: u64,
    arrays: u64,
    strings: u64,
    string_bytes: u64,
    trues: u64,
    integers: i64,
    quarters: i64,
}

impl Walk {
    fn visit(&mut self, n: &Node) {
        match n {
            Node::Object(members) => {
                self.objects += 1;
                for (k, v) in members {
                    self.string_bytes += k.len() as u64;
                    self.visit(v);
                }
            }
            Node::Array(items) => {
                self.arrays += 1;
                for v in items {
                    self.visit(v);
                }
            }
            Node::String(s) => {
                self.strings += 1;
                self.string_bytes += s.len() as u64;
            }
            Node::Integer(i) => self.integers = self.integers.wrapping_add(*i),
            Node::Real(r) => self.quarters += (r * 4.0) as i64,
            Node::True => self.trues += 1,
            Node::False | Node::Null => {}
        }
    }
}

/// BENCH_CPU when it holds a positive number, else the processors available.
fn threads() -> usize {
    match std::env::var("BENCH_CPU").ok().and_then(|v| v.parse::<usize>().ok()) {
        Some(n) if n > 0 => n,
        _ => std::thread::available_parallelism().map_or(1, |n| n.get()),
    }
}

const ROUNDS: usize = 10;

fn main() {
    let n: u64 = std::env::args().nth(1).map(|a| a.parse().unwrap()).unwrap_or(1000);
    let text = build(n);
    let next = AtomicUsize::new(0);
    let mut walks = [Walk::default(); ROUNDS];
    std::thread::scope(|s| {
        let workers: Vec<_> = (0..threads().min(ROUNDS))
            .map(|_| {
                s.spawn(|| {
                    let mut done = Vec::new();
                    loop {
                        let round = next.fetch_add(1, Ordering::Relaxed);
                        if round >= ROUNDS {
                            return done;
                        }
                        let tree = parse(&text);
                        let mut w = Walk::default();
                        w.visit(&tree);
                        drop(tree);
                        done.push((round, w));
                    }
                })
            })
            .collect();
        for h in workers {
            for (round, w) in h.join().unwrap() {
                walks[round] = w;
            }
        }
    });
    let last = walks[ROUNDS - 1];
    println!(
        "bytes={} objects={} arrays={} strings={} stringBytes={} trues={} integers={} quarters={}",
        text.len(), last.objects, last.arrays, last.strings, last.string_bytes, last.trues, last.integers, last.quarters
    );
}
