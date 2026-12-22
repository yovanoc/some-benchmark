/* mandelbrot, langage pur, multi (SPEC.md, annex A.8): the single algorithm (each pixel iterated on
 * its own in scalar 64-bit floating point, at most 50 iterations, escape test after each one, 8
 * pixels per byte) with the rows split into T = BENCH_CPU (default: the logical processors) static
 * contiguous blocks: thread t (pthread_create, then pthread_join) computes rows n*t/T to
 * n*(t+1)/T - 1 straight into the image kept in memory, which the main thread then writes at once
 * after the header. No FMA: -ffp-contract=off in build. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define ITERATIONS 50

typedef struct { int n, first, last; unsigned char *image; } Block;

static void *rows(void *arg) {
    const Block *b = arg;
    int n = b->n, row_bytes = (n + 7) / 8;
    double inv = 2.0 / n;
    for (int y = b->first; y < b->last; y++) {
        unsigned char *row = b->image + (size_t)y * row_bytes;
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
    unsigned char *image = calloc((size_t)n * row_bytes, 1);
    pthread_t th[nt];
    Block blocks[nt];
    for (int t = 0; t < nt; t++) {
        blocks[t] = (Block){n, (int)((long long)n * t / nt), (int)((long long)n * (t + 1) / nt), image};
        if (pthread_create(&th[t], NULL, rows, &blocks[t]) != 0) {
            fputs("pthread_create failed\n", stderr);
            return 1;
        }
    }
    for (int t = 0; t < nt; t++) pthread_join(th[t], NULL);
    printf("P4\n%d %d\n", n, n);
    fwrite(image, 1, (size_t)n * row_bytes, stdout);
    free(image);
    return 0;
}
