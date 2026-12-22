// spectral-norm, opt table (SPEC.md, §5.4 and annex A.13): a copy of the multi program, as §5.4
// allows when no family gains 3 %; the trials and their measurements are in JOURNAL.md. The one
// family 1 gain open to it, threads created once and a barrier between the 40 products, took
// 1.08 × the multi's time on the bench machine both with pthread_barrier_t and with an OpenMP team
// and its barrier; the compiler already inlines A(i, j) (family 4). The multi's description and
// build follow.
//
// spectral-norm, multi table (SPEC.md, annex A.13): the single's algorithm (A(i, j) divided for each
// element, one scalar sum per row in the order j = 0 … n-1), with each of the 40 matrix-vector
// products split into T = BENCH_CPU blocks of contiguous rows [n*t/T, n*(t+1)/T), one POSIX thread per
// block, created then joined for every product (pthread_create, pthread_join). The dot products and
// the output are computed on the main thread as in the single, so the result does not depend on T.

#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

typedef struct { int n, from, to, transposed; const double *v; double *out; } Block;

static double A(int i, int j) { return 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1); }

// Rows from..to-1 of A·v (Aᵗ·v if transposed).
static void *rows(void *arg) {
    const Block *b = arg;
    for (int i = b->from; i < b->to; i++) {
        double s = 0.0;
        for (int j = 0; j < b->n; j++) s += (b->transposed ? A(j, i) : A(i, j)) * b->v[j];
        b->out[i] = s;
    }
    return NULL;
}

// T: BENCH_CPU when it holds a positive integer, else the number of logical processors.
static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    return t > 0 ? t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

static void product(int n, int nt, const double *v, double *out, int transposed) {
    pthread_t th[nt];
    Block blocks[nt];
    for (int t = 0; t < nt; t++) {
        blocks[t] = (Block){n, (int)((long)n * t / nt), (int)((long)n * (t + 1) / nt), transposed, v, out};
        if (pthread_create(&th[t], NULL, rows, &blocks[t])) abort();
    }
    for (int t = 0; t < nt; t++) pthread_join(th[t], NULL);
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 5500;
    int nt = threads();
    double *u = malloc(n * sizeof *u), *v = calloc(n, sizeof *v), *tmp = calloc(n, sizeof *tmp);
    for (int i = 0; i < n; i++) u[i] = 1.0;
    for (int r = 0; r < 10; r++) {
        product(n, nt, u, tmp, 0);
        product(n, nt, tmp, v, 1);
        product(n, nt, v, tmp, 0);
        product(n, nt, tmp, u, 1);
    }
    double vBv = 0.0, vv = 0.0;
    for (int i = 0; i < n; i++) {
        vBv += u[i] * v[i];
        vv += v[i] * v[i];
    }
    printf("%.9f\n", sqrt(vBv / vv));
    return 0;
}
