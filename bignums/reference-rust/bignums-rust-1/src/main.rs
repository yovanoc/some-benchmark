use bigdecimal::{BigDecimal, Context, RoundingMode};
use num_bigint::BigInt;
use num_integer::Integer;
use std::{cmp::Ordering, num::NonZeroU64, time::Instant};

// BigDecimal's `/` uses a build-time precision; round the exact quotient explicitly.
// This benchmark only divides positive decimals.
fn divide(a: &BigDecimal, b: &BigDecimal, precision: u64) -> BigDecimal {
    let (mut n, a_scale) = a.as_bigint_and_exponent();
    let (mut d, b_scale) = b.as_bigint_and_exponent();
    let pow10 = |n: i64| BigInt::from(10).pow(u32::try_from(n).unwrap());
    let mut order = a.digits() as i64 - b.digits() as i64;
    if if order >= 0 {
        n < &d * pow10(order)
    } else {
        &n * pow10(-order) < d
    } {
        order -= 1;
    }
    let shift = precision as i64 - 1 - order;
    if shift >= 0 {
        n *= pow10(shift);
    } else {
        d *= pow10(-shift);
    }
    let (mut q, r) = n.div_rem(&d);
    match (r << 1_u32).cmp(&d) {
        Ordering::Greater => q += 1,
        Ordering::Equal if q.is_odd() => q += 1,
        _ => {}
    }
    if q == pow10(precision as i64) {
        q /= 10;
        return BigDecimal::new(q, shift + a_scale - b_scale - 1);
    }
    BigDecimal::new(q, shift + a_scale - b_scale)
}

fn calculate() -> [String; 4] {
    let mut f = BigInt::from(1);
    for k in 2..=6000 {
        f *= k;
    }

    let (mut a, mut b) = (BigInt::from(0), BigInt::from(1));
    for _ in 0..100_000 {
        let c = &a + &b;
        a = b;
        b = c;
    }

    const PRECISION: u64 = 1010;
    let ctx = Context::new(NonZeroU64::new(PRECISION).unwrap(), RoundingMode::HalfEven);
    let two = BigDecimal::from(2);
    let mut x = "1.4".parse::<BigDecimal>().unwrap();
    for _ in 0..12 {
        x = divide(
            &ctx.add_refs(&x, &divide(&two, &x, PRECISION)),
            &two,
            PRECISION,
        );
    }

    let mut e = BigDecimal::from(1);
    let mut term = BigDecimal::from(1);
    for k in 1..460 {
        term = divide(&term, &BigDecimal::from(k), PRECISION);
        e = ctx.add_refs(&e, &term);
    }

    [
        f.to_string(),
        a.to_string(),
        x.with_scale_round(1000, RoundingMode::Down)
            .to_plain_string(),
        e.with_scale_round(1000, RoundingMode::Down)
            .to_plain_string(),
    ]
}

fn main() {
    let start = Instant::now();
    let [f, fib, root, e] = calculate();
    let digit_sum: u64 = f.bytes().map(|b| u64::from(b - b'0')).sum();
    println!("6000!: {} digits, sum {digit_sum}", f.len());
    println!(
        "fib(100000): {} digits, last {}",
        fib.len(),
        &fib[fib.len() - 20..]
    );
    println!("sqrt(2): {} ... {}", &root[..12], &root[root.len() - 20..]);
    println!("e: {} ... {}", &e[..12], &e[e.len() - 20..]);
    eprintln!("time (ms): {}", start.elapsed().as_millis());
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rounds_to_significant_digits_with_half_even() {
        for (n, d, p, expected) in [
            (1, 8, 2, "0.12"),
            (3, 8, 2, "0.38"),
            (249, 2000, 2, "0.12"),
            (999, 100, 2, "10"),
            (1, 999, 2, "0.0010"),
        ] {
            assert_eq!(
                divide(&BigDecimal::from(n), &BigDecimal::from(d), p),
                expected.parse::<BigDecimal>().unwrap()
            );
        }
    }
}
