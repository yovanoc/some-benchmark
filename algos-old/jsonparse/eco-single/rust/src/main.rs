// jsonparse, single-threaded, table eco-single (see eco-single/README.md), Rust version: serde
// derive and serde_json, the JSON library of the Rust ecosystem, used as its users use it: the text
// is deserialized into the types of the document, then walked.
// Builds the document of n records, writes it once, then parses the text 10 times and walks each
// document; prints the size of the text and the totals of the last walk.
use serde::{Deserialize, Serialize};

// The document of n records (eco-single/README.md); serde writes the fields in this order.
#[derive(Serialize, Deserialize)]
struct Depth {
    value: i64,
}

#[derive(Serialize, Deserialize)]
struct Nested {
    depth: Depth,
}

#[derive(Serialize, Deserialize)]
struct Record {
    active: bool,
    big: i64,
    id: i64,
    name: String,
    nested: Nested,
    note: String,
    scores: Vec<f64>,
    tags: Vec<String>,
}

#[derive(Serialize, Deserialize)]
struct Document {
    count: i64,
    records: Vec<Record>,
}

struct Gen {
    state: u64,
}

impl Gen {
    fn next(&mut self) -> u64 {
        self.state = self.state.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        self.state >> 33
    }

    fn record(&mut self, i: u64) -> Record {
        let active = self.next() % 2 == 0;
        let big = (self.next() % 1000000007) as i64 * 1000;
        let name = format!("user-{}", self.next() % 1000000);
        let note = if i % 16 == 0 { "line\n\"quoted\"\\end".to_string() } else { format!("note {}", i) };
        let scores = (0..4).map(|_| (2 * (self.next() % 200000) + 1) as f64 / 4.0).collect();
        let count = self.next() % 4;
        let tags = (0..count).map(|_| format!("t{}", self.next() % 50)).collect();
        Record { active, big, id: i as i64, name, nested: Nested { depth: Depth { value: (i % 1000) as i64 } }, note, scores, tags }
    }
}

fn build(n: u64) -> Document {
    let mut g = Gen { state: 42 };
    Document { count: n as i64, records: (0..n).map(|i| g.record(i)).collect() }
}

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

// Bytes of the member names of each object.
const DOCUMENT_KEYS: usize = "count".len() + "records".len();
const RECORD_KEYS: usize = "active".len() + "big".len() + "id".len() + "name".len() + "nested".len() + "note".len() + "scores".len() + "tags".len();
const NESTED_KEYS: usize = "depth".len();
const DEPTH_KEYS: usize = "value".len();

impl Walk {
    fn document(&mut self, d: &Document) {
        self.objects += 1;
        self.arrays += 1;
        self.string_bytes += DOCUMENT_KEYS as u64;
        self.integers = self.integers.wrapping_add(d.count);
        for r in &d.records {
            self.record(r);
        }
    }

    fn record(&mut self, r: &Record) {
        self.objects += 3; // the record, nested and depth
        self.arrays += 2; // scores and tags
        self.string_bytes += (RECORD_KEYS + NESTED_KEYS + DEPTH_KEYS) as u64;
        self.trues += r.active as u64;
        self.integers = self.integers.wrapping_add(r.big).wrapping_add(r.id).wrapping_add(r.nested.depth.value);
        self.strings += 2 + r.tags.len() as u64;
        self.string_bytes += (r.name.len() + r.note.len()) as u64;
        for s in &r.scores {
            self.quarters += (s * 4.0) as i64;
        }
        for t in &r.tags {
            self.string_bytes += t.len() as u64;
        }
    }
}

fn main() {
    let n: u64 = std::env::args().nth(1).map(|a| a.parse().unwrap()).unwrap_or(1000);
    let text = serde_json::to_vec(&build(n)).unwrap();
    let mut last = Walk::default();
    for _ in 0..10 {
        let document: Document = serde_json::from_slice(&text).unwrap();
        let mut w = Walk::default();
        w.document(&document);
        last = w;
    }
    println!(
        "bytes={} objects={} arrays={} strings={} stringBytes={} trues={} integers={} quarters={}",
        text.len(), last.objects, last.arrays, last.strings, last.string_bytes, last.trues, last.integers, last.quarters
    );
}
