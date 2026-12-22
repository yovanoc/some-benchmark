// jsonserialize, single-threaded, the plain algorithm of the single-thread table (see single/README.md),
// Rust version: a tree of nodes boxed one by one (objects: Vec of (key, node) pairs; arrays: Vec of
// nodes), written by a hand-written recursive serializer into a growing Vec<u8>, then a
// hand-written CRC-32 on a 256-entry table.
// 10 times, builds the document of n records and writes it in compact form; prints the size
// and the CRC-32 (IEEE) of the last text.
use std::io::Write;

enum Node {
    Bool(bool),
    Int(i64),
    Float(f64),
    Str(String),
    Array(Vec<Box<Node>>),
    Object(Vec<(&'static str, Box<Node>)>),
}

struct Gen {
    state: u64,
}

impl Gen {
    fn next(&mut self) -> u64 {
        self.state = self.state.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        self.state >> 33
    }

    fn record(&mut self, i: u64) -> Box<Node> {
        let mut r = Vec::new();
        r.push(("active", Box::new(Node::Bool(self.next() % 2 == 0))));
        r.push(("big", Box::new(Node::Int((self.next() % 1000000007) as i64 * 1000))));
        r.push(("id", Box::new(Node::Int(i as i64))));
        r.push(("name", Box::new(Node::Str(format!("user-{}", self.next() % 1000000)))));
        let depth = Box::new(Node::Object(vec![("value", Box::new(Node::Int((i % 1000) as i64)))]));
        r.push(("nested", Box::new(Node::Object(vec![("depth", depth)]))));
        let note = if i % 16 == 0 { "line\n\"quoted\"\\end".to_string() } else { format!("note {}", i) };
        r.push(("note", Box::new(Node::Str(note))));
        let mut scores = Vec::new();
        for _ in 0..4 {
            scores.push(Box::new(Node::Float((2 * (self.next() % 200000) + 1) as f64 / 4.0)));
        }
        r.push(("scores", Box::new(Node::Array(scores))));
        let count = self.next() % 4;
        let mut tags = Vec::new();
        for _ in 0..count {
            tags.push(Box::new(Node::Str(format!("t{}", self.next() % 50))));
        }
        r.push(("tags", Box::new(Node::Array(tags))));
        Box::new(Node::Object(r))
    }
}

fn build(n: u64) -> Box<Node> {
    let mut g = Gen { state: 42 };
    let mut records = Vec::new();
    for i in 0..n {
        records.push(g.record(i));
    }
    Box::new(Node::Object(vec![
        ("count", Box::new(Node::Int(n as i64))),
        ("records", Box::new(Node::Array(records))),
    ]))
}

fn string(out: &mut Vec<u8>, s: &str) {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    out.push(b'"');
    for &c in s.as_bytes() {
        match c {
            b'"' => out.extend_from_slice(b"\\\""),
            b'\\' => out.extend_from_slice(b"\\\\"),
            b'\n' => out.extend_from_slice(b"\\n"),
            b'\r' => out.extend_from_slice(b"\\r"),
            b'\t' => out.extend_from_slice(b"\\t"),
            0..=0x1f => out.extend_from_slice(&[b'\\', b'u', b'0', b'0', HEX[(c >> 4) as usize], HEX[(c & 15) as usize]]),
            _ => out.push(c),
        }
    }
    out.push(b'"');
}

fn serialize(out: &mut Vec<u8>, n: &Node) {
    match n {
        Node::Bool(b) => out.extend_from_slice(if *b { b"true" } else { b"false" }),
        Node::Int(i) => write!(out, "{}", i).unwrap(),
        // {}: the shortest text that reads back the same double, never an exponent.
        Node::Float(f) => write!(out, "{}", f).unwrap(),
        Node::Str(s) => string(out, s),
        Node::Array(items) => {
            out.push(b'[');
            for (k, v) in items.iter().enumerate() {
                if k > 0 {
                    out.push(b',');
                }
                serialize(out, v);
            }
            out.push(b']');
        }
        Node::Object(members) => {
            out.push(b'{');
            for (k, (key, v)) in members.iter().enumerate() {
                if k > 0 {
                    out.push(b',');
                }
                string(out, key);
                out.push(b':');
                serialize(out, v);
            }
            out.push(b'}');
        }
    }
}

fn main() {
    let n: u64 = std::env::args().nth(1).map(|a| a.parse().unwrap()).unwrap_or(1000);
    let mut text = Vec::new();
    for _ in 0..10 {
        let document = build(n);
        text = Vec::new();
        serialize(&mut text, &document);
    }
    let mut table = [0u32; 256];
    for k in 0..256u32 {
        let mut c = k;
        for _ in 0..8 {
            c = if c & 1 != 0 { 0xEDB88320 ^ (c >> 1) } else { c >> 1 };
        }
        table[k as usize] = c;
    }
    let mut crc = 0xFFFFFFFFu32;
    for b in &text {
        crc = table[((crc ^ *b as u32) & 0xFF) as usize] ^ (crc >> 8);
    }
    println!("bytes={} crc32={}", text.len(), crc ^ 0xFFFFFFFF);
}
