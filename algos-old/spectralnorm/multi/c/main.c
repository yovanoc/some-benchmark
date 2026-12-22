/* spectral-norm, multithreaded, the plain algorithm of the multi-thread table (see multi/README.md):
 * the single-thread algorithm, each matrix-vector product split into BENCH_CPU blocks of
 * contiguous rows, one POSIX thread per block, created then joined for every product. */
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

typedef struct { int n, from, to, transposed; const double *v; double *out; } Job;

static double A(int i, int j) { return 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1); }

static void *rows(void *arg) {
    Job *job = arg;
    for (int i = job->from; i < job->to; i++) {
        double s = 0;
        for (int j = 0; j < job->n; j++) s += (job->transposed ? A(j, i) : A(i, j)) * job->v[j];
        job->out[i] = s;
    }
    return NULL;
}

static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    return t > 0 ? t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

static void product(int n, int nt, const double *v, double *out, int transposed) {
    pthread_t th[nt];
    Job jobs[nt];
    for (int t = 0; t < nt; t++) {
        jobs[t] = (Job){n, (int)((long)n * t / nt), (int)((long)n * (t + 1) / nt), transposed, v, out};
        pthread_create(&th[t], NULL, rows, &jobs[t]);
    }
    for (int t = 0; t < nt; t++) pthread_join(th[t], NULL);
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 5500;
    int nt = threads();
    double *u = malloc(n * sizeof(double)), *v = malloc(n * sizeof(double)), *t = malloc(n * sizeof(double));
    for (int i = 0; i < n; i++) u[i] = 1;
    for (int i = 0; i < 10; i++) {
        product(n, nt, u, t, 0); product(n, nt, t, v, 1);
        product(n, nt, v, t, 0); product(n, nt, t, u, 1);
    }
    double vBv = 0, vv = 0;
    for (int i = 0; i < n; i++) { vBv += u[i] * v[i]; vv += v[i] * v[i]; }
    printf("%.9f\n", sqrt(vBv / vv));
    return 0;
}
