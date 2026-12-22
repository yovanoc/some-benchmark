// jsonparse, table eco-single (SPEC.md, annex A.5), Rust: serde_json (§6.4) with serde's derive,
// used as its users use it: typed deserialization into the types of the document, strings owned
// (String). Builds the document of n records and writes it once with serde_json, then 10 times:
// deserializes the text into a new Document, walks its fields in document order (the name of a
// member is that of its field) and drops it. Prints the length of the text and the counters
// summed over the 10 walks.
use serde::{Deserialize, Serialize};

// The document; serde writes the fields in this order, the alphabetical one.
#[derive(Serialize, Deserialize)]
struct Document {
    count: i64,
    records: Vec<Record>,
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
struct Nested {
    depth: Depth,
}

#[derive(Serialize, Deserialize)]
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

impl Counters {
    /// A member: the bytes of its name.
    fn member(&mut self, name: &str) {
        self.string_bytes += name.len() as u64;
    }

    fn string(&mut self, s: &str) {
        self.strings += 1;
        self.string_bytes += s.len() as u64;
    }

    fn document(&mut self, d: &Document) {
        self.objects += 1;
        self.member("count");
        self.integers += d.count;
        self.member("records");
        self.arrays += 1;
        for r in &d.records {
            self.record(r);
        }
    }

    fn record(&mut self, r: &Record) {
        self.objects += 1;
        self.member("active");
        if r.active {
            self.trues += 1;
        }
        self.member("big");
        self.integers += r.big;
        self.member("id");
        self.integers += r.id;
        self.member("name");
        self.string(&r.name);
        self.member("nested");
        self.nested(&r.nested);
        self.member("note");
        self.string(&r.note);
        self.member("scores");
        self.arrays += 1;
        for s in &r.scores {
            self.quarters += (s * 4.0) as i64; // `as` truncates toward zero
        }
        self.member("tags");
        self.arrays += 1;
        for t in &r.tags {
            self.string(t);
        }
    }

    fn nested(&mut self, n: &Nested) {
        self.objects += 1;
        self.member("depth");
        self.depth(&n.depth);
    }

    fn depth(&mut self, d: &Depth) {
        self.objects += 1;
        self.member("value");
        self.integers += d.value;
    }
}

fn main() {
    let n: u64 = std::env::args().nth(1).map_or(1000, |a| a.parse().expect("n: a number"));
    let text = serde_json::to_vec(&build(n)).unwrap();
    let mut c = Counters::default();
    for _ in 0..10 {
        let document: Document = serde_json::from_slice(&text).unwrap();
        c.document(&document);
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
