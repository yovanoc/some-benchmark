// spectral-norm, single table (SPEC.md, annex A.13), one thread: 10 rounds of v = AᵗA·u, u = AᵗA·v,
// with A(i, j) = 1 / ((i+j)(i+j+1)/2 + i + 1), the denominator computed in integers then divided
// for each element (no cached matrix, no approximate reciprocal), and one scalar sum per row in the
// order j = 0 … n-1; then sqrt(u·v / v·v), each dot product a single sum in index order, printed
// with 9 decimals.

#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static double A(int i, int j) { return 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1); }

static void Av(int n, const double *v, double *out) {
    for (int i = 0; i < n; i++) {
        double s = 0.0;
        for (int j = 0; j < n; j++) s += A(i, j) * v[j];
        out[i] = s;
    }
}

static void Atv(int n, const double *v, double *out) {
    for (int i = 0; i < n; i++) {
        double s = 0.0;
        for (int j = 0; j < n; j++) s += A(j, i) * v[j];
        out[i] = s;
    }
}

static void AtAv(int n, const double *v, double *out, double *tmp) {
    Av(n, v, tmp);
    Atv(n, tmp, out);
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 5500;
    double *u = malloc(n * sizeof *u), *v = calloc(n, sizeof *v), *tmp = calloc(n, sizeof *tmp);
    for (int i = 0; i < n; i++) u[i] = 1.0;
    for (int r = 0; r < 10; r++) {
        AtAv(n, u, v, tmp);
        AtAv(n, v, u, tmp);
    }
    double vBv = 0.0, vv = 0.0;
    for (int i = 0; i < n; i++) {
        vBv += u[i] * v[i];
        vv += v[i] * v[i];
    }
    printf("%.9f\n", sqrt(vBv / vv));
    return 0;
}
