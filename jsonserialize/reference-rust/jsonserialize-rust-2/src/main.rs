// JSON building and writing benchmark, Rust version 2: simd-json values with the mimalloc
// allocator (keys are borrowed static strings, small objects are vectors that keep the insertion
// order). 10 times, builds the document of n records (examples/jsonparse/src/JsonDocument.tenor)
// and writes it in compact form; prints the size and the CRC-32 (IEEE) of the last text. rust-1
// is the serde_json::Value version.
use simd_json::prelude::*;
use std::borrow::Cow;

#[global_allocator]
static GLOBAL: mimalloc::MiMalloc = mimalloc::MiMalloc;

use simd_json::borrowed::{Object, Value};
use simd_json::StaticNode;

struct Gen {
    state: u64,
}

fn obj(capacity: usize) -> Object<'static> {
    Object::with_capacity_and_hasher(capacity, Default::default())
}

fn int(v: i64) -> Value<'static> {
    Value::Static(StaticNode::I64(v))
}

fn text(s: String) -> Value<'static> {
    Value::String(Cow::Owned(s))
}

fn numbered(prefix: &str, value: u64, digits: usize) -> Value<'static> {
    use std::fmt::Write;
    let mut s = String::with_capacity(prefix.len() + digits);
    s.push_str(prefix);
    write!(s, "{}", value).unwrap();
    text(s)
}

impl Gen {
    fn next(&mut self) -> u64 {
        self.state = self.state.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        self.state >> 33
    }

    /// Members in alphabetical order, as in every version (examples/jsonparse/src/JsonDocument.tenor).
    fn record(&mut self, i: u64) -> Value<'static> {
        let mut r = obj(9);
        r.insert(Cow::Borrowed("active"), Value::Static(StaticNode::Bool(self.next() % 2 == 0)));
        r.insert(Cow::Borrowed("big"), int((self.next() % 1000000007) as i64 * 1000));
        r.insert(Cow::Borrowed("id"), int(i as i64));
        r.insert(Cow::Borrowed("name"), numbered("user-", self.next() % 1000000, 6));
        let mut depth = obj(1);
        depth.insert(Cow::Borrowed("value"), int((i % 1000) as i64));
        let mut nested = obj(1);
        nested.insert(Cow::Borrowed("depth"), Value::from(depth));
        r.insert(Cow::Borrowed("nested"), Value::from(nested));
        let note = if i % 16 == 0 { Value::String(Cow::Borrowed("line\n\"quoted\"\\end")) } else { text(format!("note {}", i)) };
        r.insert(Cow::Borrowed("note"), note);
        let mut scores = Vec::with_capacity(4);
        for _ in 0..4 {
            scores.push(Value::Static(StaticNode::F64((2 * (self.next() % 200000) + 1) as f64 / 4.0)));
        }
        r.insert(Cow::Borrowed("scores"), Value::Array(Box::new(scores)));
        let count = self.next() % 4;
        let mut tags = Vec::with_capacity(count as usize);
        for _ in 0..count {
            tags.push(numbered("t", self.next() % 50, 2));
        }
        r.insert(Cow::Borrowed("tags"), Value::Array(Box::new(tags)));
        Value::from(r)
    }
}

/// The document of n records described in examples/jsonparse/src/JsonDocument.tenor.
fn build(n: u64) -> Value<'static> {
    let mut g = Gen { state: 42 };
    let mut records = Vec::with_capacity(n as usize);
    for i in 0..n {
        records.push(g.record(i));
    }
    let mut root = obj(2);
    root.insert(Cow::Borrowed("count"), int(n as i64));
    root.insert(Cow::Borrowed("records"), Value::Array(Box::new(records)));
    Value::from(root)
}

fn main() {
    let n: u64 = std::env::args().nth(1).map(|a| a.parse().unwrap()).unwrap_or(1000);
    let mut text = Vec::new();
    for _ in 0..10 {
        let document = build(n);
        text = document.encode().into_bytes();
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
