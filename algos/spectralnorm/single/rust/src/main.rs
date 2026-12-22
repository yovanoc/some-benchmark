// spectral-norm, single table (SPEC.md, annex A.13), one thread: 10 rounds of v = AᵗA·u, u = AᵗA·v,
// with A(i, j) = 1 / ((i+j)(i+j+1)/2 + i + 1), the denominator computed in integers then divided
// for each element (no cached matrix, no approximate reciprocal), and one scalar sum per row in the
// order j = 0 … n-1; then sqrt(u·v / v·v), each dot product a single sum in index order, printed
// with 9 decimals.

fn a(i: usize, j: usize) -> f64 {
    1.0 / ((i + j) * (i + j + 1) / 2 + i + 1) as i64 as f64 // signed: one cvtsi2sd on x86-64-v1, as C int; usize→f64 takes several
}

fn av(v: &[f64], out: &mut [f64]) {
    let n = v.len();
    for i in 0..n {
        let mut s = 0.0;
        for j in 0..n {
            s += a(i, j) * v[j];
        }
        out[i] = s;
    }
}

fn atv(v: &[f64], out: &mut [f64]) {
    let n = v.len();
    for i in 0..n {
        let mut s = 0.0;
        for j in 0..n {
            s += a(j, i) * v[j];
        }
        out[i] = s;
    }
}

fn atav(v: &[f64], out: &mut [f64], tmp: &mut [f64]) {
    av(v, tmp);
    atv(tmp, out);
}

fn main() {
    let n: usize = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(5500);
    let mut u = vec![1.0; n];
    let mut v = vec![0.0; n];
    let mut tmp = vec![0.0; n];
    for _ in 0..10 {
        atav(&u, &mut v, &mut tmp);
        atav(&v, &mut u, &mut tmp);
    }
    let (mut vbv, mut vv) = (0.0, 0.0);
    for i in 0..n {
        vbv += u[i] * v[i];
        vv += v[i] * v[i];
    }
    println!("{:.9}", (vbv / vv).sqrt());
}
