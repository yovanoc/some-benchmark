// jsonserialize, table eco-single (SPEC.md, annex A.6), Rust: serde_json (§6.4) with serde's
// derive, used as its users use it: the document is built in its own types (fields declared in
// alphabetical order), then serialized. 10 times: builds the document of n records (generator
// from state 42) and writes it in compact form with serde_json::to_vec. Prints the bytes of the
// 10 texts and the CRC-32 (IEEE, the single's: hand-written on a 256-entry table) of the last one.
use serde::Serialize;

// The document; serde writes the fields in this order, the alphabetical one.
#[derive(Serialize)]
struct Document {
    count: i64,
    records: Vec<Record>,
}

#[derive(Serialize)]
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

#[derive(Serialize)]
struct Nested {
    depth: Depth,
}

#[derive(Serialize)]
struct Depth {
    value: i64,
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

    /// Record i, each draw in writing order (the count of tags before the tags).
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

fn main() {
    let n: u64 = std::env::args().nth(1).map_or(1000, |a| a.parse().expect("n: a number"));
    let mut bytes = 0;
    let mut last = Vec::new();
    for round in 0..10 {
        let document = build(n);
        let text = serde_json::to_vec(&document).unwrap();
        bytes += text.len();
        if round == 9 {
            last = text;
        }
    }
    println!("bytes={} crc32={}", bytes, crc32(&last));
}
