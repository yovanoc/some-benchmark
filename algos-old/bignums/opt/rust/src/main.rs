// bignums, optimized table (see SPEC.md, section 5.4): the single-thread algorithm, with the 4r
// computations (four per round, every round independent) taken one by one from an atomic counter by
// BENCH_CPU scoped threads (std::thread::scope); the lines of the last round are printed. As in the
// single-thread table (see single/README.md): 6000!, fib(100000), sqrt(2) and e to 1000 decimals on
// multiprecision integers (Newton and a fixed-point series), each converted to decimal text, the
// whole repeated r times, with the multiprecision arithmetic written here: magnitudes in 32-bit
// limbs (base 2^32, least significant first) in a growable array, 64-bit intermediate products,
// schoolbook operations, Knuth's algorithm D for the long division, decimal text by repeated
// division by 10^9.

use std::fmt::Write as _;
use std::sync::atomic::{AtomicUsize, Ordering};

/// A natural number: limbs least significant first, no leading zero limb, empty for zero.
#[derive(Clone, Default)]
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

    /// self += y
    fn add(&mut self, y: &Big) {
        let (xn, yn) = (self.d.len(), y.d.len());
        let n = xn.max(yn);
        self.d.resize(n + 1, 0);
        let mut carry = 0u64;
        for i in 0..n {
            let s = carry + self.d[i] as u64 + if i < yn { y.d[i] as u64 } else { 0 };
            self.d[i] = s as u32;
            carry = s >> 32;
        }
        self.d[n] = carry as u32;
        self.trim();
    }
    /// self *= m
    fn mul_small(&mut self, m: u32) {
        let mut carry = 0u64;
        for l in self.d.iter_mut() {
            let p = *l as u64 * m as u64 + carry;
            *l = p as u32;
            carry = p >> 32;
        }
        self.d.push(carry as u32);
        self.trim();
    }

    /// self /= m, returns self % m
    fn div_small(&mut self, m: u32) -> u32 {
        let mut rem = 0u64;
        for l in self.d.iter_mut().rev() {
            let cur = rem << 32 | *l as u64;
            *l = (cur / m as u64) as u32;
            rem = cur % m as u64;
        }
        self.trim();
        rem as u32
    }
}

fn cmp(a: &Big, b: &Big) -> i32 {
    if a.d.len() != b.d.len() {
        return if a.d.len() < b.d.len() { -1 } else { 1 };
    }
    for i in (0..a.d.len()).rev() {
        if a.d[i] != b.d[i] {
            return if a.d[i] < b.d[i] { -1 } else { 1 };
        }
    }
    0
}

/// a / b (truncated), Knuth's algorithm D.
fn divide(a: &Big, b: &Big) -> Big {
    if b.d.len() == 1 {
        let mut q = a.clone();
        q.div_small(b.d[0]);
        return q;
    }
    if cmp(a, b) < 0 {
        return Big::default();
    }
    let (m, n) = (a.d.len(), b.d.len());
    let s = b.d[n - 1].leading_zeros();
    let mut vn = vec![0u32; n];
    let mut un = vec![0u32; m + 1];
    for i in (1..n).rev() {
        vn[i] = b.d[i] << s | ((b.d[i - 1] as u64) >> (32 - s)) as u32;
    }
    vn[0] = b.d[0] << s;
    un[m] = ((a.d[m - 1] as u64) >> (32 - s)) as u32;
    for i in (1..m).rev() {
        un[i] = a.d[i] << s | ((a.d[i - 1] as u64) >> (32 - s)) as u32;
    }
    un[0] = a.d[0] << s;
    let mut q = Big { d: vec![0u32; m - n + 1] };
    let (vtop, vnext) = (vn[n - 1] as u64, vn[n - 2] as u64);
    for j in (0..=m - n).rev() {
        let num = (un[j + n] as u64) << 32 | un[j + n - 1] as u64;
        let (mut qhat, mut rhat) = (num / vtop, num % vtop);
        while qhat >> 32 != 0 || qhat * vnext > (rhat << 32 | un[j + n - 2] as u64) {
            qhat -= 1;
            rhat += vtop;
            if rhat >> 32 != 0 {
                break;
            }
        }
        let (mut carry, mut borrow) = (0u64, 0u64);
        for i in 0..n {
            let p = qhat * vn[i] as u64 + carry;
            carry = p >> 32;
            let t = (un[i + j] as u64).wrapping_sub(p as u32 as u64).wrapping_sub(borrow);
            un[i + j] = t as u32;
            borrow = t >> 63;
        }
        let t = (un[j + n] as u64).wrapping_sub(carry).wrapping_sub(borrow);
        un[j + n] = t as u32;
        if t >> 63 != 0 {
            // qhat was one too large: add the divisor back
            qhat -= 1;
            carry = 0;
            for i in 0..n {
                let u = un[i + j] as u64 + vn[i] as u64 + carry;
                un[i + j] = u as u32;
                carry = u >> 32;
            }
            un[j + n] = un[j + n].wrapping_add(carry as u32);
        }
        q.d[j] = qhat as u32;
    }
    q.trim();
    q
}

/// Decimal text of x, by repeated division of a copy by 10^9.
fn text(x: &Big) -> String {
    let mut t = x.clone();
    let mut chunks = Vec::new();
    while !t.d.is_empty() {
        chunks.push(t.div_small(1_000_000_000));
    }
    let Some(top) = chunks.pop() else { return "0".to_string() };
    let mut s = top.to_string();
    for c in chunks.iter().rev() {
        write!(s, "{:09}", c).unwrap();
    }
    s
}

fn power10(e: u32) -> Big {
    let mut x = Big::small(1);
    for _ in 0..e {
        x.mul_small(10);
    }
    x
}

fn decimals(name: &str, t: &str) -> String {
    format!("{}: {}.{} ... {}", name, &t[..1], &t[1..11], &t[t.len() - 20..])
}

fn factorial() -> String {
    let mut f = Big::small(1);
    for k in 2..=6000u32 {
        f.mul_small(k);
    }
    let t = text(&f);
    let sum: u64 = t.bytes().map(|c| (c - b'0') as u64).sum();
    format!("6000!: {} digits, sum {}", t.len(), sum)
}

fn fibonacci() -> String {
    let mut a = Big::small(0);
    let mut b = Big::small(1);
    for _ in 0..100000 {
        // (a, b) = (b, a + b)
        a.add(&b);
        std::mem::swap(&mut a, &mut b);
    }
    let t = text(&a);
    format!("fib(100000): {} digits, last {}", t.len(), &t[t.len() - 20..])
}

fn sqrt2() -> String {
    let mut s = power10(2000); // s = 2 * 10^2000
    s.mul_small(2);
    let mut x = power10(999); // x = 14 * 10^999 (1.4)
    x.mul_small(14);
    for _ in 0..12 {
        // x = (x + s / x) / 2
        let q = divide(&s, &x);
        x.add(&q);
        x.div_small(2);
    }
    decimals("sqrt(2)", &text(&x))
}

fn euler() -> String {
    let one = power10(1010); // fixed point: 1010 decimals
    let mut term = one.clone();
    let mut e = one.clone();
    for k in 1..460u32 {
        // term = term / k ; e = e + term
        term.div_small(k);
        e.add(&term);
    }
    let e = divide(&e, &power10(10)); // keep 1000 decimals
    decimals("e", &text(&e))
}

fn threads() -> usize {
    match std::env::var("BENCH_CPU").ok().and_then(|v| v.parse::<usize>().ok()) {
        Some(t) if t > 0 => t,
        _ => std::thread::available_parallelism().map_or(1, |n| n.get()),
    }
}

fn main() {
    let r: usize = std::env::args().nth(1).and_then(|a| a.parse().ok()).unwrap_or(1).max(1);
    let tasks = 4 * r;
    let next = AtomicUsize::new(0);
    let mut rounds = vec![[String::new(), String::new(), String::new(), String::new()]; r];
    std::thread::scope(|scope| {
        let workers: Vec<_> = (0..threads())
            .map(|_| {
                scope.spawn(|| {
                    let mut done = Vec::new();
                    loop {
                        let j = next.fetch_add(1, Ordering::Relaxed);
                        if j >= tasks {
                            break done;
                        }
                        let line = match j % 4 {
                            0 => factorial(),
                            1 => fibonacci(),
                            2 => sqrt2(),
                            _ => euler(),
                        };
                        done.push((j, line));
                    }
                })
            })
            .collect();
        for w in workers {
            for (j, line) in w.join().unwrap() {
                rounds[j / 4][j % 4] = line;
            }
        }
    });
    for l in &rounds[r - 1] {
        println!("{}", l);
    }
}
