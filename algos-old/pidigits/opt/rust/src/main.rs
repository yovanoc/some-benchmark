// pidigits, optimized table (see SPEC.md, section 5.4): the program of the single-thread table, since no
// feature of the optimized table applies to this sequential computation; as there (see
// single/README.md): the spigot of Gibbons (num, acc, den), one term per step and one digit test
// with two divisions, with the multiprecision arithmetic written here: magnitudes in 32-bit limbs
// (base 2^32, least significant first) in a growable array plus a sign for acc, 64-bit intermediate
// products, schoolbook operations, Knuth's algorithm D for the long division.

use std::io::{self, Write};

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

    /// self -= y, self >= y
    fn sub(&mut self, y: &Big) {
        let yn = y.d.len();
        let mut borrow = 0u64;
        for i in 0..self.d.len() {
            let t = (self.d[i] as u64)
                .wrapping_sub(if i < yn { y.d[i] as u64 } else { 0 })
                .wrapping_sub(borrow);
            self.d[i] = t as u32;
            borrow = t >> 63;
        }
        self.trim();
    }

    /// self = y - self, y >= self
    fn rsub(&mut self, y: &Big) {
        self.d.resize(y.d.len(), 0);
        let mut borrow = 0u64;
        for i in 0..y.d.len() {
            let t = (y.d[i] as u64).wrapping_sub(self.d[i] as u64).wrapping_sub(borrow);
            self.d[i] = t as u32;
            borrow = t >> 63;
        }
        self.trim();
    }

    /// (self, *neg) += (y, yneg): signed addition of magnitude and sign
    fn add_signed(&mut self, neg: &mut bool, y: &Big, yneg: bool) {
        if *neg == yneg {
            self.add(y);
        } else if cmp(self, y) >= 0 {
            self.sub(y);
        } else {
            self.rsub(y);
            *neg = yneg;
        }
        if self.d.is_empty() {
            *neg = false;
        }
    }
    /// self = a * m
    fn mul_small_from(&mut self, a: &Big, m: u32) {
        let n = a.d.len();
        self.d.resize(n + 1, 0);
        let mut carry = 0u64;
        for i in 0..n {
            let p = a.d[i] as u64 * m as u64 + carry;
            self.d[i] = p as u32;
            carry = p >> 32;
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

fn main() {
    let n: usize = std::env::args().nth(1).and_then(|a| a.parse().ok()).unwrap_or(27);
    let stdout = io::stdout();
    let mut out = io::BufWriter::new(stdout.lock());
    let mut num = Big::small(1);
    let mut acc = Big::small(0);
    let mut den = Big::small(1);
    let (mut d3, mut d4, mut t) = (Big::default(), Big::default(), Big::default());
    let mut accneg = false;
    let mut line = [0u8; 10];
    let mut i = 0usize;
    let mut k = 0u32;
    while i < n {
        k += 1;
        let k2 = 2 * k + 1;
        t.mul_small_from(&num, 2); // acc = (acc + 2 num) * k2
        acc.add_signed(&mut accneg, &t, false);
        acc.mul_small(k2);
        den.mul_small(k2); // den = den * k2
        num.mul_small(k); // num = num * k
        if accneg || cmp(&num, &acc) > 0 {
            continue;
        }
        d3.mul_small_from(&num, 3); // d3 = (3 num + acc) / den
        d3.add(&acc);
        d3 = divide(&d3, &den);
        d4.mul_small_from(&num, 4); // d4 = (4 num + acc) / den
        d4.add(&acc);
        d4 = divide(&d4, &den);
        if cmp(&d3, &d4) != 0 {
            continue;
        }
        let digit = d3.d.first().copied().unwrap_or(0);
        line[i % 10] = b'0' + digit as u8;
        i += 1;
        if i % 10 == 0 {
            out.write_all(&line).unwrap();
            writeln!(out, "\t:{}", i).unwrap();
        }
        t.mul_small_from(&den, digit); // acc = (acc - digit den) * 10
        acc.add_signed(&mut accneg, &t, true);
        acc.mul_small(10);
        num.mul_small(10); // num = num * 10
    }
    if i % 10 != 0 {
        for c in &mut line[i % 10..] {
            *c = b' ';
        }
        out.write_all(&line).unwrap();
        writeln!(out, "\t:{}", i).unwrap();
    }
}
