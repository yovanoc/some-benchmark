// jsonserialize, table opt (SPEC.md §5.4 and annex A.6), Rust, no library. The single's algorithm,
// one round after the other: 10 times, builds the document of n records (generator from state 42)
// as a tree of nodes boxed one by one (objects: Vec of (key, node) pairs in insertion order,
// arrays: Vec of nodes, every list born empty), writes it with the hand-written recursive
// serializer into a Vec<u8> born empty (strings escaped by hand, numbers through the standard
// library's Display), then frees the tree. Prints the bytes of the 10 texts and the CRC-32 (IEEE,
// hand-written on a 256-entry table) of the last one.
// One feature of §5.4, family 1, inside each round, with BENCH_CPU std::thread::scope threads and
// contiguous blocks of records: the generator runs on the main thread, in order, and keeps its
// draws (as fasta's multi does); each thread builds one block of records from them, appended in
// order to the records array. The serializer splits an array of at least PAR_MIN elements into
// blocks, each written by its own thread into its own buffer, appended in order to the text. The
// records are freed by the threads in the blocks they were built in.
use std::io::Write;

/// The smallest array whose elements are written and freed by several threads.
const PAR_MIN: usize = 256;

/// A node, boxed one by one.
enum Node {
    Bool(bool),
    Int(i64),
    Float(f64),
    Str(String),
    Array(Vec<Box<Node>>),
    Object(Vec<(&'static str, Box<Node>)>), // insertion order, no hash table
}

/// state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
struct Gen {
    state: u64,
}

impl Gen {
    fn next(&mut self) -> u64 {
        self.state = self.state.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        self.state >> 33
    }

    /// The draws of one record, in writing order: active, big, name and the 4 scores, the count
    /// of tags, then the tags. r < 2^31 fits in a u32.
    fn draws(&mut self, out: &mut Vec<u32>) {
        for _ in 0..7 {
            out.push(self.next() as u32);
        }
        let count = self.next();
        out.push(count as u32);
        for _ in 0..count % 4 {
            out.push(self.next() as u32);
        }
    }
}

/// The draws of a block of records, taken in order.
struct Draws<'a>(std::slice::Iter<'a, u32>);

impl Draws<'_> {
    fn next(&mut self) -> u64 {
        *self.0.next().unwrap() as u64
    }

    /// Record i, members in alphabetical order, as in the single.
    fn record(&mut self, i: u64) -> Box<Node> {
        let mut r = Vec::new();
        r.push(("active", Box::new(Node::Bool(self.next() % 2 == 0))));
        r.push(("big", Box::new(Node::Int((self.next() % 1000000007) as i64 * 1000))));
        r.push(("id", Box::new(Node::Int(i as i64))));
        r.push(("name", Box::new(Node::Str(format!("user-{}", self.next() % 1000000)))));
        let mut depth = Vec::new();
        depth.push(("value", Box::new(Node::Int((i % 1000) as i64))));
        let mut nested = Vec::new();
        nested.push(("depth", Box::new(Node::Object(depth))));
        r.push(("nested", Box::new(Node::Object(nested))));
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

/// Block j of the t contiguous blocks of 0..len.
fn block(j: usize, t: usize, len: usize) -> std::ops::Range<usize> {
    j * len / t..(j + 1) * len / t
}

fn build(n: u64, t: usize) -> Box<Node> {
    let mut g = Gen { state: 42 };
    let mut draws = Vec::new();
    let mut starts = Vec::new(); // the first draw of each block, then the end
    for j in 0..t {
        starts.push(draws.len());
        for _ in block(j, t, n as usize) {
            g.draws(&mut draws);
        }
    }
    starts.push(draws.len());
    let mut records = Vec::new();
    std::thread::scope(|s| {
        let blocks: Vec<_> = (0..t)
            .map(|j| {
                let mut d = Draws(draws[starts[j]..starts[j + 1]].iter());
                s.spawn(move || {
                    let mut part = Vec::new();
                    for i in block(j, t, n as usize) {
                        part.push(d.record(i as u64));
                    }
                    part
                })
            })
            .collect();
        for b in blocks {
            records.append(&mut b.join().unwrap());
        }
    });
    let mut root = Vec::new();
    root.push(("count", Box::new(Node::Int(n as i64))));
    root.push(("records", Box::new(Node::Array(records))));
    Box::new(Node::Object(root))
}

/// \" \\ \n \r \t, \u00xx for the other bytes under 0x20, the rest as is.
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

/// The serializer of the single; with t > 1, the elements of a large array are split into t
/// contiguous blocks, each written by its own thread into its own buffer, appended in order.
fn write(out: &mut Vec<u8>, n: &Node, t: usize) {
    match n {
        Node::Bool(b) => out.extend_from_slice(if *b { b"true" } else { b"false" }),
        Node::Int(i) => write!(out, "{}", i).unwrap(),
        // Display of f64: the shortest text that reads back the same double, never an exponent.
        Node::Float(f) => write!(out, "{}", f).unwrap(),
        Node::Str(s) => string(out, s),
        Node::Array(items) if t > 1 && items.len() >= PAR_MIN => {
            out.push(b'[');
            std::thread::scope(|s| {
                let blocks: Vec<_> = (0..t)
                    .map(|j| {
                        let range = block(j, t, items.len());
                        s.spawn(move || {
                            let mut part = Vec::new();
                            for k in range {
                                if k > 0 {
                                    part.push(b',');
                                }
                                write(&mut part, &items[k], 1);
                            }
                            part
                        })
                    })
                    .collect();
                for b in blocks {
                    out.extend_from_slice(&b.join().unwrap());
                }
            });
            out.push(b']');
        }
        Node::Array(items) => {
            out.push(b'[');
            for (k, v) in items.iter().enumerate() {
                if k > 0 {
                    out.push(b',');
                }
                write(out, v, t);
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
                write(out, v, t);
            }
            out.push(b'}');
        }
    }
}

/// Frees the tree; with t > 1, the elements of a large array are freed by t threads, in the
/// contiguous blocks of `build`, so that each thread frees what one thread allocated.
fn free(n: Box<Node>, t: usize) {
    match *n {
        Node::Object(members) => {
            for (_, v) in members {
                free(v, t);
            }
        }
        Node::Array(mut items) if t > 1 && items.len() >= PAR_MIN => {
            let len = items.len();
            let mut blocks = Vec::new();
            for j in (1..t).rev() {
                blocks.push(items.split_off(block(j, t, len).start));
            }
            blocks.push(items);
            std::thread::scope(|s| {
                for b in blocks {
                    s.spawn(move || drop(b));
                }
            });
        }
        _ => {}
    }
}

/// CRC-32 (IEEE): the table of the reflected polynomial 0xEDB88320, then one step per byte.
fn crc32(text: &[u8]) -> u32 {
    let mut table = [0u32; 256];
    for (k, entry) in table.iter_mut().enumerate() {
        let mut c = k as u32;
        for _ in 0..8 {
            c = if c & 1 != 0 { 0xEDB88320 ^ (c >> 1) } else { c >> 1 };
        }
        *entry = c;
    }
    let mut crc = 0xFFFFFFFFu32;
    for &o in text {
        crc = table[((crc ^ o as u32) & 0xFF) as usize] ^ (crc >> 8);
    }
    crc ^ 0xFFFFFFFF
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
    let mut bytes = 0;
    let mut last = Vec::new();
    for _ in 0..10 {
        let tree = build(n, t);
        let mut text = Vec::new();
        write(&mut text, &tree, t);
        bytes += text.len();
        last = text;
        free(tree, t);
    }
    println!("bytes={} crc32={}", bytes, crc32(&last));
}
