// jsonserialize, single-threaded, table eco-single (see eco-single/README.md), Rust version: serde
// derive and serde_json, the JSON library of the Rust ecosystem, used as its users use it: the
// document is built in its own types, then serialized.
// 10 times, builds the document of n records and writes it in compact form; prints the size and
// the CRC-32 (IEEE) of the last text.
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

fn main() {
    let n: u64 = std::env::args().nth(1).map(|a| a.parse().unwrap()).unwrap_or(1000);
    let mut text = Vec::new();
    for _ in 0..10 {
        let document = build(n);
        text = serde_json::to_vec(&document).unwrap();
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
