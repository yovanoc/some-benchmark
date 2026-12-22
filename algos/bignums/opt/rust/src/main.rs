// bignums, opt (SPEC.md, §5.4 and annex A.1): the single program, plus family 1 (standard threads,
// free split). The rounds run one after the other; inside a round, its four independent
// computations are taken one by one, longest first, from an atomic counter by min(BENCH_CPU, 4)
// threads (std::thread::scope, the main thread included), each with its own integers.
// The computations, on multiprecision naturals, each converted to decimal text: 6000! (f = f * k for
// k = 2..6000), fib(100000) (a = a + b, then a and b swapped), sqrt(2) to 1000 decimals
// (s = 2 * 10^2000, x = 14 * 10^999, twelve Newton steps x = (x + s / x) / 2) and e to 1000
// decimals (term = 10^1010, e = term, then term = term / k and e = e + term for k = 1..459, and
// e = e / 10^10). The four run r times; the lines of the last round are printed, then the total
// length of the 4r decimal texts.
// The arithmetic is written here: 32-bit limbs in base 2^32, least significant first, no leading
// zero limb, in a Vec; 64-bit intermediate products and carries; one-pass addition, and
// multiplication and division by a one-limb number; Knuth's algorithm D for the long division;
// decimal text by repeated division of a copy by 10^9.

use std::cmp::Ordering;
use std::fmt::Write as _;
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use std::sync::OnceLock;
use std::thread;

/// A natural number: limbs least significant first, no leading zero limb, empty for zero.
#[derive(Clone)]
struct Big {
    d: Vec<u32>,
}

impl Big {
    fn small(v: u32) -> Big {
        let mut x = Big { d: vec![v] };
        x.trim();
        x
    }

    fn trim(&mut self) {
        while self.d.last() == Some(&0) {
            self.d.pop();
        }
    }

    /// self = self + y: one pass, carry propagated.
    fn add(&mut self, y: &Big) {
        if self.d.len() < y.d.len() {
            self.d.resize(y.d.len(), 0);
        }
        let (low, high) = self.d.split_at_mut(y.d.len());
        let mut carry = 0u64;
        for (x, &v) in low.iter_mut().zip(&y.d) {
            let s = *x as u64 + v as u64 + carry;
            *x = s as u32;
            carry = s >> 32;
        }
        for x in high {
            let s = *x as u64 + carry;
            *x = s as u32;
            carry = s >> 32;
        }
        if carry != 0 {
            self.d.push(carry as u32);
        }
    }

    /// self = self * m: one pass, 64-bit carry.
    fn mul_small(&mut self, m: u32) {
        let mut carry = 0u64;
        for x in &mut self.d {
            let p = *x as u64 * m as u64 + carry;
            *x = p as u32;
            carry = p >> 32;
        }
        if carry != 0 {
            self.d.push(carry as u32);
        }
        self.trim(); // m = 0
    }

    /// self = self / m, returns self % m: one pass from the most significant limb.
    fn div_small(&mut self, m: u32) -> u32 {
        let mut rem = 0u64;
        for x in self.d.iter_mut().rev() {
            let cur = rem << 32 | *x as u64;
            *x = (cur / m as u64) as u32;
            rem = cur % m as u64;
        }
        self.trim();
        rem as u32
    }
}

/// Number of limbs, then limbs from the most significant.
fn cmp(a: &Big, b: &Big) -> Ordering {
    a.d.len().cmp(&b.d.len()).then_with(|| a.d.iter().rev().cmp(b.d.iter().rev()))
}

/// a / b, truncated: Knuth's algorithm D (TAOCP vol. 2, 4.3.1) in base 2^32, on copies of a and b
/// shifted left until the top bit of b is set; a one-limb divisor goes through div_small.
fn divide(a: &Big, b: &Big) -> Big {
    if b.d.len() == 1 {
        let mut q = a.clone();
        q.div_small(b.d[0]);
        return q;
    }
    if cmp(a, b) == Ordering::Less {
        return Big { d: Vec::new() };
    }
    let (m, n) = (a.d.len(), b.d.len());
    let s = b.d[n - 1].leading_zeros();
    // The u64 shift gives 0 where a u32 shift by 32 (s = 0) would overflow.
    let mut vn = vec![0u32; n];
    for i in (1..n).rev() {
        vn[i] = b.d[i] << s | (b.d[i - 1] as u64 >> (32 - s)) as u32;
    }
    vn[0] = b.d[0] << s;
    let mut un = vec![0u32; m + 1];
    un[m] = (a.d[m - 1] as u64 >> (32 - s)) as u32;
    for i in (1..m).rev() {
        un[i] = a.d[i] << s | (a.d[i - 1] as u64 >> (32 - s)) as u32;
    }
    un[0] = a.d[0] << s;
    let mut q = Big { d: vec![0u32; m - n + 1] };
    let (vtop, vnext) = (vn[n - 1] as u64, vn[n - 2] as u64);
    for j in (0..=m - n).rev() {
        // Estimate from the two top limbs, corrected by the next limb of the divisor.
        let top = (un[j + n] as u64) << 32 | un[j + n - 1] as u64;
        let (mut qhat, mut rhat) = (top / vtop, top % vtop);
        while qhat >> 32 != 0 || qhat * vnext > (rhat << 32 | un[j + n - 2] as u64) {
            qhat -= 1;
            rhat += vtop;
            if rhat >> 32 != 0 {
                break;
            }
        }
        // un[j..=j+n] -= qhat * vn
        let u = &mut un[j..=j + n];
        let (mut carry, mut borrow) = (0u64, 0u64);
        for (x, &v) in u.iter_mut().zip(&vn) {
            let p = qhat * v as u64 + carry;
            carry = p >> 32;
            let t = (*x as u64).wrapping_sub(p as u32 as u64).wrapping_sub(borrow);
            *x = t as u32;
            borrow = t >> 63;
        }
        let t = (u[n] as u64).wrapping_sub(carry).wrapping_sub(borrow);
        u[n] = t as u32;
        if t >> 63 != 0 {
            // qhat was one too large: add the divisor back.
            qhat -= 1;
            let mut carry = 0u64;
            for (x, &v) in u.iter_mut().zip(&vn) {
                let s = *x as u64 + v as u64 + carry;
                *x = s as u32;
                carry = s >> 32;
            }
            u[n] = u[n].wrapping_add(carry as u32);
        }
        q.d[j] = qhat as u32;
    }
    q.trim();
    q
}

/// Decimal text: repeated division of a copy by 10^9, the chunks written from the last one, on 9
/// digits padded with zeros except the first.
fn text(x: &Big) -> String {
    let mut t = x.clone();
    let mut chunks = Vec::new();
    while !t.d.is_empty() {
        chunks.push(t.div_small(1_000_000_000));
    }
    let mut s = chunks.pop().unwrap_or(0).to_string();
    for c in chunks.iter().rev() {
        write!(s, "{c:09}").unwrap();
    }
    s
}

/// 10^n: 1 multiplied n times by 10.
fn power10(n: u32) -> Big {
    let mut x = Big::small(1);
    for _ in 0..n {
        x.mul_small(10);
    }
    x
}

fn decimals(name: &str, t: &str) -> String {
    format!("{name}: {}.{} ... {}", &t[..1], &t[1..11], &t[t.len() - 20..])
}

// Each computation returns its line and the length of its decimal text.

fn factorial() -> (String, usize) {
    let mut f = Big::small(1);
    for k in 2..=6000 {
        f.mul_small(k);
    }
    let t = text(&f);
    let sum: u32 = t.bytes().map(|c| (c - b'0') as u32).sum();
    (format!("6000!: {} digits, sum {sum}", t.len()), t.len())
}

fn fibonacci() -> (String, usize) {
    let mut a = Big::small(0);
    let mut b = Big::small(1);
    for _ in 0..100_000 {
        a.add(&b);
        std::mem::swap(&mut a, &mut b);
    }
    let t = text(&a);
    (format!("fib(100000): {} digits, last {}", t.len(), &t[t.len() - 20..]), t.len())
}

fn sqrt2() -> (String, usize) {
    let mut s = power10(2000);
    s.mul_small(2);
    let mut x = power10(999);
    x.mul_small(14);
    for _ in 0..12 {
        let q = divide(&s, &x);
        x.add(&q);
        x.div_small(2);
    }
    let t = text(&x);
    (decimals("sqrt(2)", &t), t.len())
}

fn euler() -> (String, usize) {
    let mut term = power10(1010);
    let mut e = term.clone();
    for k in 1..=459 {
        term.div_small(k);
        e.add(&term);
    }
    let e = divide(&e, &power10(10));
    let t = text(&e);
    (decimals("e", &t), t.len())
}

type Computation = fn() -> (String, usize);

/// The four computations of a round, longest first, each with the index of its line.
const TASKS: [(usize, Computation); 4] = [(1, fibonacci), (0, factorial), (2, sqrt2), (3, euler)];

/// One round: its four independent computations taken one by one from an atomic counter by
/// `threads` threads, the calling one included.
fn round(threads: usize) -> [(String, usize); 4] {
    let next = AtomicUsize::new(0);
    let lines: [OnceLock<(String, usize)>; 4] = Default::default();
    let work = || {
        while let Some(&(line, task)) = TASKS.get(next.fetch_add(1, Relaxed)) {
            lines[line].set(task()).unwrap();
        }
    };
    thread::scope(|s| {
        for _ in 1..threads {
            s.spawn(work);
        }
        work();
    });
    lines.map(|l| l.into_inner().unwrap())
}

fn threads() -> usize {
    std::env::var("BENCH_CPU").ok().and_then(|s| s.parse().ok()).filter(|&t| t > 0)
        .unwrap_or_else(|| thread::available_parallelism().map_or(1, |p| p.get()))
}

fn main() {
    let r: u32 = std::env::args().nth(1).and_then(|a| a.parse().ok()).unwrap_or(1);
    let threads = threads().min(TASKS.len());
    let mut last: [(String, usize); 4] = Default::default();
    let mut digits = 0;
    for _ in 0..r {
        last = round(threads);
        digits += last.iter().map(|(_, len)| len).sum::<usize>();
    }
    for (line, _) in &last {
        println!("{line}");
    }
    println!("digits: {digits}");
}
