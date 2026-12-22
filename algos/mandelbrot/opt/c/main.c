/* mandelbrot, langage pur, opt (SPEC.md, annex A.8 and §5.4): the single algorithm (each pixel
 * iterated on its own in scalar 64-bit floating point, at most 50 iterations, escape test after
 * each one, 8 pixels per byte) on standard threads with a dynamic split (§5.4, family 1): the
 * image, kept in memory, is cut into 64 * T blocks of contiguous rows, and T = BENCH_CPU threads
 * (default: the logical processors; pthread_create, then pthread_join) take them one at a time
 * from a C11 atomic counter, so the heavy rows across the middle of the set are shared out instead
 * of falling to the middle blocks of the multi's static split. The main thread then writes the
 * image row by row through the buffered stdout of the C library, as the single does. No FMA:
 * -ffp-contract=off in build. */
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define ITERATIONS 50

typedef struct { int n, blocks; unsigned char *image; atomic_int next; } Work;

static void rows(int n, int first, int last, unsigned char *image) {
    int row_bytes = (n + 7) / 8;
    double inv = 2.0 / n;
    for (int y = first; y < last; y++) {
        unsigned char *row = image + (size_t)y * row_bytes;
        double ci = y * inv - 1.0;
        for (int x = 0; x < n; x++) {
            double cr = x * inv - 1.5;
            double zr = 0.0, zi = 0.0, tr = 0.0, ti = 0.0;
            int i = 0;
            while (i < ITERATIONS && tr + ti <= 4.0) {
                zi = 2.0 * zr * zi + ci;
                zr = tr - ti + cr;
                tr = zr * zr;
                ti = zi * zi;
                i++;
            }
            if (tr + ti <= 4.0) row[x / 8] |= 0x80 >> (x % 8);
        }
    }
}

/* Takes blocks of rows from the shared counter until none is left. */
static void *worker(void *arg) {
    Work *w = arg;
    for (int b; (b = atomic_fetch_add_explicit(&w->next, 1, memory_order_relaxed)) < w->blocks;)
        rows(w->n, (int)((long long)w->n * b / w->blocks), (int)((long long)w->n * (b + 1) / w->blocks), w->image);
    return NULL;
}

/* BENCH_CPU when it holds a positive integer, else the logical processors. */
static int threads(void) {
    const char *s = getenv("BENCH_CPU");
    int t = s ? atoi(s) : 0;
    return t > 0 ? t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 200;
    int row_bytes = (n + 7) / 8, nt = threads();
    Work work = {n, 64 * nt, calloc((size_t)n * row_bytes, 1), 0};
    pthread_t th[nt];
    for (int t = 0; t < nt; t++) {
        if (pthread_create(&th[t], NULL, worker, &work) != 0) {
            fputs("pthread_create failed\n", stderr);
            return 1;
        }
    }
    for (int t = 0; t < nt; t++) pthread_join(th[t], NULL);
    printf("P4\n%d %d\n", n, n);
    for (int y = 0; y < n; y++) fwrite(work.image + (size_t)y * row_bytes, 1, row_bytes, stdout);
    free(work.image);
    return 0;
}
