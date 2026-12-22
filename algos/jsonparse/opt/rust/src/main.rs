// jsonparse, table opt (SPEC.md §5.4 and annex A.5), Rust, no library. The single's algorithm: the
// program writes the document of n records itself as compact JSON (members in alphabetical order,
// every string through an escaping function, numbers in the standard library's shortest form),
// then 10 times, one round after the other: parses the text with a hand-written recursive-descent
// parser (one function per kind of value) into a tree of nodes boxed one by one (objects: Vec of
// (key, node) pairs in text order, arrays: Vec of nodes, strings decoded into their own buffer),
// walks the tree recursively and drops it. Prints the length of the text and the counters summed
// over the 10 walks.
// One feature of §5.4, family 1: the walk of an array of at least PAR_MIN elements (the records)
// is split into BENCH_CPU contiguous blocks, each walked by its own std::thread::scope thread, and
// their counters are added. The parser stays sequential, and the tree is freed by the thread that
// allocated it, as in the single: freeing it from other threads would contend on its allocator.
use std::io::Write;

// ---- Writing the document ----

/// state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
struct Gen {
    state: u64,
}

impl Gen {
    fn next(&mut self) -> u64 {
        self.state = self.state.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        self.state >> 33
    }
}

/// A JSON string: \" \\ \n \r \t, \u00xx for the other control characters.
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

/// The byte before a member ('{' or ','), its name and the colon.
fn key(b: &mut Vec<u8>, before: u8, name: &str) {
    b.push(before);
    put_str(b, name);
    b.push(b':');
}

/// Record i, each draw of the generator in writing order (the count of tags before the tags).
fn record(b: &mut Vec<u8>, g: &mut Gen, i: u64) {
    key(b, b'{', "active");
    write!(b, "{}", g.next() % 2 == 0).unwrap();
    key(b, b',', "big");
    write!(b, "{}", (g.next() % 1000000007) as i64 * 1000).unwrap();
    key(b, b',', "id");
    write!(b, "{}", i as i64).unwrap();
    key(b, b',', "name");
    put_str(b, &format!("user-{}", g.next() % 1000000));
    key(b, b',', "nested");
    key(b, b'{', "depth");
    key(b, b'{', "value");
    write!(b, "{}", (i % 1000) as i64).unwrap();
    b.extend_from_slice(b"}}");
    key(b, b',', "note");
    if i % 16 == 0 {
        put_str(b, "line\n\"quoted\"\\end");
    } else {
        put_str(b, &format!("note {}", i));
    }
    key(b, b',', "scores");
    b.push(b'[');
    for k in 0..4 {
        if k > 0 {
            b.push(b',');
        }
        // Display of f64: the shortest text that reads back the same double, never an exponent.
        write!(b, "{}", (2 * (g.next() % 200000) + 1) as f64 / 4.0).unwrap();
    }
    b.push(b']');
    key(b, b',', "tags");
    b.push(b'[');
    let count = g.next() % 4;
    for k in 0..count {
        if k > 0 {
            b.push(b',');
        }
        put_str(b, &format!("t{}", g.next() % 50));
    }
    b.extend_from_slice(b"]}");
}

fn document(n: u64) -> Vec<u8> {
    let mut g = Gen { state: 42 };
    let mut b = Vec::new();
    key(&mut b, b'{', "count");
    write!(b, "{}", n as i64).unwrap();
    key(&mut b, b',', "records");
    b.push(b'[');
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

/// A node, boxed one by one.
enum Node {
    Object(Vec<(Vec<u8>, Box<Node>)>), // members in text order, no hash table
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

impl Parser<'_> {
    fn error(&self) -> ! {
        panic!("invalid JSON at byte {}", self.i)
    }

    /// The current byte, 0 past the end.
    fn peek(&self) -> u8 {
        self.s.get(self.i).copied().unwrap_or(0)
    }

    fn ws(&mut self) {
        while matches!(self.peek(), b' ' | b'\t' | b'\n' | b'\r') {
            self.i += 1;
        }
    }

    fn expect(&mut self, c: u8) {
        if self.peek() != c {
            self.error();
        }
        self.i += 1;
    }

    fn value(&mut self) -> Box<Node> {
        self.ws();
        match self.peek() {
            b'{' => self.object(),
            b'[' => self.array(),
            b'"' => Box::new(Node::String(self.string())),
            b't' => self.literal(b"true", Node::True),
            b'f' => self.literal(b"false", Node::False),
            b'n' => self.literal(b"null", Node::Null),
            b'-' | b'0'..=b'9' => self.number(),
            _ => self.error(),
        }
    }

    fn object(&mut self) -> Box<Node> {
        self.expect(b'{');
        let mut members = Vec::new();
        self.ws();
        if self.peek() == b'}' {
            self.i += 1;
            return Box::new(Node::Object(members));
        }
        loop {
            self.ws();
            let key = self.string();
            self.ws();
            self.expect(b':');
            members.push((key, self.value()));
            self.ws();
            match self.peek() {
                b',' => self.i += 1,
                b'}' => {
                    self.i += 1;
                    return Box::new(Node::Object(members));
                }
                _ => self.error(),
            }
        }
    }

    fn array(&mut self) -> Box<Node> {
        self.expect(b'[');
        let mut items = Vec::new();
        self.ws();
        if self.peek() == b']' {
            self.i += 1;
            return Box::new(Node::Array(items));
        }
        loop {
            items.push(self.value());
            self.ws();
            match self.peek() {
                b',' => self.i += 1,
                b']' => {
                    self.i += 1;
                    return Box::new(Node::Array(items));
                }
                _ => self.error(),
            }
        }
    }

    /// The string at the current quote, decoded into a buffer of its raw length (the decoded
    /// text is never longer); ends after the closing quote.
    fn string(&mut self) -> Vec<u8> {
        self.expect(b'"');
        let mut end = self.i;
        loop {
            match self.s.get(end) {
                Some(b'"') => break,
                Some(b'\\') => end += 2,
                Some(&c) if c >= 0x20 => end += 1,
                _ => {
                    self.i = end; // a control character, or the end of the text
                    self.error();
                }
            }
        }
        let mut out = Vec::with_capacity(end - self.i);
        while self.i < end {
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
                        let at = self.i;
                        self.i += 2;
                        let low = self.hex4();
                        if (0xDC00..0xE000).contains(&low) {
                            c = 0x10000 + ((c - 0xD800) << 10) + (low - 0xDC00);
                        } else {
                            self.i = at; // not a pair: that escape is read on its own
                        }
                    }
                    let ch = char::from_u32(c).unwrap_or_else(|| self.error()); // a lone surrogate
                    out.extend_from_slice(ch.encode_utf8(&mut [0; 4]).as_bytes());
                }
                _ => {
                    self.i -= 1;
                    self.error();
                }
            }
        }
        self.i += 1;
        out
    }

    fn hex4(&mut self) -> u32 {
        let mut v = 0;
        for _ in 0..4 {
            let Some(d) = (self.peek() as char).to_digit(16) else { self.error() };
            v = v << 4 | d;
            self.i += 1;
        }
        v
    }

    /// -?(0|[1-9][0-9]*)(.[0-9]+)?([eE][+-]?[0-9]+)? : without '.', 'e' or 'E', an int64
    /// accumulated digit by digit; else a real, converted by the standard library.
    fn number(&mut self) -> Box<Node> {
        let start = self.i;
        let negative = self.peek() == b'-';
        if negative {
            self.i += 1;
        }
        let mut v: i64 = 0; // built negative, so that i64::MIN fits
        let mut overflow = false;
        match self.peek() {
            b'0' => self.i += 1,
            b'1'..=b'9' => {
                while let c @ b'0'..=b'9' = self.peek() {
                    match v.checked_mul(10).and_then(|v| v.checked_sub((c - b'0') as i64)) {
                        Some(n) => v = n,
                        None => overflow = true, // an error only if the number is an integer
                    }
                    self.i += 1;
                }
            }
            _ => self.error(),
        }
        let mut real = false;
        if self.peek() == b'.' {
            real = true;
            self.i += 1;
            self.digits();
        }
        if matches!(self.peek(), b'e' | b'E') {
            real = true;
            self.i += 1;
            if matches!(self.peek(), b'+' | b'-') {
                self.i += 1;
            }
            self.digits();
        }
        if real {
            let text = std::str::from_utf8(&self.s[start..self.i]).unwrap();
            return Box::new(Node::Real(text.parse().unwrap()));
        }
        match if negative { Some(v) } else { v.checked_neg() } {
            Some(v) if !overflow => Box::new(Node::Integer(v)),
            _ => self.error(), // beyond int64
        }
    }

    /// One digit or more.
    fn digits(&mut self) {
        if !self.peek().is_ascii_digit() {
            self.error();
        }
        while self.peek().is_ascii_digit() {
            self.i += 1;
        }
    }

    fn literal(&mut self, word: &[u8], node: Node) -> Box<Node> {
        if !self.s[self.i..].starts_with(word) {
            self.error();
        }
        self.i += word.len();
        Box::new(node)
    }
}

fn parse(text: &[u8]) -> Box<Node> {
    let mut p = Parser { s: text, i: 0 };
    let root = p.value();
    p.ws();
    if p.i != text.len() {
        p.error();
    }
    root
}

// ---- The walk ----

#[derive(Default)]
struct Counters {
    objects: u64,
    arrays: u64,
    strings: u64,
    string_bytes: u64,
    trues: u64,
    integers: i64,
    quarters: i64,
}

/// The smallest array whose elements are walked by several threads.
const PAR_MIN: usize = 256;

impl Counters {
    /// The walk of the single; with t > 1, the elements of a large array are split into t
    /// contiguous blocks, each walked by its own thread (sums: the same in any order).
    fn visit(&mut self, n: &Node, t: usize) {
        match n {
            Node::Object(members) => {
                self.objects += 1;
                for (k, v) in members {
                    self.string_bytes += k.len() as u64;
                    self.visit(v, t);
                }
            }
            Node::Array(items) if t > 1 && items.len() >= PAR_MIN => {
                self.arrays += 1;
                std::thread::scope(|s| {
                    let blocks: Vec<_> = items
                        .chunks(items.len().div_ceil(t))
                        .map(|block| {
                            s.spawn(move || {
                                let mut c = Counters::default();
                                for v in block {
                                    c.visit(v, 1);
                                }
                                c
                            })
                        })
                        .collect();
                    for b in blocks {
                        self.add(b.join().unwrap());
                    }
                });
            }
            Node::Array(items) => {
                self.arrays += 1;
                for v in items {
                    self.visit(v, t);
                }
            }
            Node::String(s) => {
                self.strings += 1;
                self.string_bytes += s.len() as u64;
            }
            Node::Integer(v) => self.integers += v,
            Node::Real(v) => self.quarters += (v * 4.0) as i64, // `as` truncates toward zero
            Node::True => self.trues += 1,
            Node::False | Node::Null => {}
        }
    }

    fn add(&mut self, c: Counters) {
        self.objects += c.objects;
        self.arrays += c.arrays;
        self.strings += c.strings;
        self.string_bytes += c.string_bytes;
        self.trues += c.trues;
        self.integers += c.integers;
        self.quarters += c.quarters;
    }
}

/// BENCH_CPU when it holds a positive number, else the processors available.
fn threads() -> usize {
    match std::env::var("BENCH_CPU").ok().and_then(|v| v.parse::<usize>().ok()) {
        Some(t) if t > 0 => t,
        _ => std::thread::available_parallelism().map_or(1, |p| p.get()),
    }
}

fn main() {
    let n: u64 = std::env::args().nth(1).map_or(1000, |a| a.parse().expect("n: a number"));
    let t = threads();
    let text = document(n);
    let mut c = Counters::default();
    for _ in 0..10 {
        let tree = parse(&text);
        c.visit(&tree, t);
        drop(tree);
    }
    println!(
        "bytes={} objects={} arrays={} strings={} stringBytes={} trues={} integers={} quarters={}",
        10 * text.len(), // the bytes of the 10 analyses
        c.objects,
        c.arrays,
        c.strings,
        c.string_bytes,
        c.trues,
        c.integers,
        c.quarters
    );
}
