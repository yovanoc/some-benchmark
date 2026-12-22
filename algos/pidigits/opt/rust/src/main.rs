// pidigits, opt (SPEC.md, §5.4 and annex A.10): a copy of the single program. The spigot is
// sequential, each term needing the previous one, and no family of §5.4 is expected to win 3 % on
// it: see JOURNAL.md, opt table. The single's description follows.
//
// pidigits, single (SPEC.md, annex A.10): Gibbons' spigot on multiprecision integers. For each term
// k: acc = (acc + 2 * num) * (2k + 1), den = den * (2k + 1), num = num * k; when num <= acc, two
// long divisions d3 = (3 * num + acc) / den and d4 = (4 * num + acc) / den; when they agree, d3 is
// the next digit, printed (10 a line, then a tab and the count) and taken out:
// acc = (acc - d3 * den) * 10, num = num * 10.
// The arithmetic is written here: magnitudes in 32-bit limbs in base 2^32, least significant first,
// no leading zero limb, in a Vec, plus a sign that only acc uses; the six numbers acc, num, den, t,
// d3 and d4 are created once and every operation writes its result into the array of its variable;
// 64-bit intermediate products and carries; one-pass addition and subtraction, multiplication by a
// one-limb number; Knuth's algorithm D for the long division, whose normalized copies are the only
// arrays allocated in the loop.

use std::cmp::Ordering;
use std::io::{self, BufWriter, Write};

/// An integer: magnitude in limbs least significant first, no leading zero limb, empty for zero,
/// and a sign (zero is positive).
struct Big {
    d: Vec<u32>,
    neg: bool,
}

impl Big {
    fn small(v: u32) -> Big {
        let mut x = Big { d: vec![v], neg: false };
        x.trim();
        x
    }

    fn trim(&mut self) {
        while self.d.last() == Some(&0) {
            self.d.pop();
        }
    }

    /// |self| = |self| + |y|: one pass, carry propagated.
    fn add_abs(&mut self, y: &[u32]) {
        if self.d.len() < y.len() {
            self.d.resize(y.len(), 0);
        }
        let (low, high) = self.d.split_at_mut(y.len());
        let mut carry = 0u64;
        for (x, &v) in low.iter_mut().zip(y) {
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

    /// |self| = |self| - |y|, |self| >= |y|: one pass, borrow propagated.
    fn sub_abs(&mut self, y: &[u32]) {
        let (low, high) = self.d.split_at_mut(y.len());
        let mut borrow = 0u64;
        for (x, &v) in low.iter_mut().zip(y) {
            let t = (*x as u64).wrapping_sub(v as u64).wrapping_sub(borrow);
            *x = t as u32;
            borrow = t >> 63;
        }
        for x in high {
            let t = (*x as u64).wrapping_sub(borrow);
            *x = t as u32;
            borrow = t >> 63;
        }
        self.trim();
    }

    /// |self| = |y| - |self|, |y| >= |self|: one pass, borrow propagated.
    fn rsub_abs(&mut self, y: &[u32]) {
        self.d.resize(y.len(), 0);
        let mut borrow = 0u64;
        for (x, &v) in self.d.iter_mut().zip(y) {
            let t = (v as u64).wrapping_sub(*x as u64).wrapping_sub(borrow);
            *x = t as u32;
            borrow = t >> 63;
        }
        self.trim();
    }

    /// self = self + y (yneg false) or self - y (yneg true), y >= 0: equal signs add the magnitudes,
    /// else the smaller magnitude is subtracted from the larger, which gives its sign.
    fn add_signed(&mut self, y: &[u32], yneg: bool) {
        if self.neg == yneg {
            self.add_abs(y);
        } else if cmp_abs(&self.d, y) != Ordering::Less {
            self.sub_abs(y);
        } else {
            self.rsub_abs(y);
            self.neg = yneg;
        }
        if self.d.is_empty() {
            self.neg = false;
        }
    }

    /// self = a * m, a >= 0: one pass, 64-bit carry.
    fn mul_from(&mut self, a: &Big, m: u32) {
        self.d.resize(a.d.len(), 0);
        let mut carry = 0u64;
        for (x, &v) in self.d.iter_mut().zip(&a.d) {
            let p = v as u64 * m as u64 + carry;
            *x = p as u32;
            carry = p >> 32;
        }
        if carry != 0 {
            self.d.push(carry as u32);
        }
        self.trim(); // m = 0
    }

    /// self = self * m: one pass, 64-bit carry; the sign stays.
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

    /// self = self / m, self >= 0: one pass from the most significant limb.
    fn div_small(&mut self, m: u32) {
        let mut rem = 0u64;
        for x in self.d.iter_mut().rev() {
            let cur = rem << 32 | *x as u64;
            *x = (cur / m as u64) as u32;
            rem = cur % m as u64;
        }
        self.trim();
    }

    /// self = self / b, self >= 0 and b > 0, truncated: 0 if self < b, div_small if b has one limb,
    /// else Knuth's algorithm D (TAOCP vol. 2, 4.3.1) in base 2^32 on copies of self and b shifted
    /// left until the top bit of b is set, the quotient written into self's array.
    fn div(&mut self, b: &Big) {
        if cmp(self, b) == Ordering::Less {
            self.d.clear();
            return;
        }
        if b.d.len() == 1 {
            self.div_small(b.d[0]);
            return;
        }
        let (m, n) = (self.d.len(), b.d.len());
        let s = b.d[n - 1].leading_zeros();
        // The u64 shift gives 0 where a u32 shift by 32 (s = 0) would overflow.
        let mut vn = vec![0u32; n];
        for i in (1..n).rev() {
            vn[i] = b.d[i] << s | (b.d[i - 1] as u64 >> (32 - s)) as u32;
        }
        vn[0] = b.d[0] << s;
        let a = &self.d;
        let mut un = vec![0u32; m + 1];
        un[m] = (a[m - 1] as u64 >> (32 - s)) as u32;
        for i in (1..m).rev() {
            un[i] = a[i] << s | (a[i - 1] as u64 >> (32 - s)) as u32;
        }
        un[0] = a[0] << s;
        self.d.truncate(m - n + 1); // every quotient limb is written below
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
            self.d[j] = qhat as u32;
        }
        self.trim();
    }
}

/// Magnitudes: number of limbs, then limbs from the most significant.
fn cmp_abs(a: &[u32], b: &[u32]) -> Ordering {
    a.len().cmp(&b.len()).then_with(|| a.iter().rev().cmp(b.iter().rev()))
}

/// Sign, then magnitudes.
fn cmp(a: &Big, b: &Big) -> Ordering {
    match (a.neg, b.neg) {
        (false, true) => Ordering::Greater,
        (true, false) => Ordering::Less,
        (false, false) => cmp_abs(&a.d, &b.d),
        (true, true) => cmp_abs(&b.d, &a.d),
    }
}

fn main() -> io::Result<()> {
    let n: usize = std::env::args().nth(1).and_then(|a| a.parse().ok()).unwrap_or(27);
    let mut out = BufWriter::new(io::stdout().lock());
    let mut num = Big::small(1);
    let mut acc = Big::small(0);
    let mut den = Big::small(1);
    let mut t = Big::small(0);
    let mut d3 = Big::small(0);
    let mut d4 = Big::small(0);
    let mut k = 0u32;
    let mut i = 0;
    while i < n {
        k += 1;
        let k2 = 2 * k + 1;
        t.mul_from(&num, 2); // acc = (acc + 2 * num) * k2
        acc.add_signed(&t.d, false);
        acc.mul_small(k2);
        den.mul_small(k2);
        num.mul_small(k);
        if cmp(&num, &acc) == Ordering::Greater {
            continue;
        }
        d3.mul_from(&num, 3); // d3 = (3 * num + acc) / den, acc >= num > 0 here
        d3.add_abs(&acc.d);
        d3.div(&den);
        d4.mul_from(&num, 4); // d4 = (4 * num + acc) / den
        d4.add_abs(&acc.d);
        d4.div(&den);
        if cmp(&d3, &d4) != Ordering::Equal {
            continue;
        }
        let digit = d3.d.first().copied().unwrap_or(0);
        write!(out, "{digit}")?;
        i += 1;
        if i % 10 == 0 {
            writeln!(out, "\t:{i}")?;
        }
        t.mul_from(&den, digit); // acc = (acc - d3 * den) * 10
        acc.add_signed(&t.d, true);
        acc.mul_small(10);
        num.mul_small(10);
    }
    if i % 10 != 0 {
        writeln!(out, "{:w$}\t:{i}", "", w = 10 - i % 10)?;
    }
    out.flush()
}
