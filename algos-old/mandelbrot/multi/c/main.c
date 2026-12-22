/* mandelbrot, multithreaded, the plain algorithm of the multi-thread table (see multi/README.md):
 * the single-thread algorithm on BENCH_CPU blocks of contiguous rows, one POSIX thread per block,
 * the image kept in memory and written once all the threads are joined. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define ITERATIONS 50

typedef struct { int n, row_bytes, first, last; unsigned char *image; } Job;

static void *rows(void *arg) {
    Job *job = arg;
    double inv = 2.0 / job->n;
    for (int y = job->first; y < job->last; y++) {
        unsigned char *row = job->image + (size_t)y * job->row_bytes;
        double ci = y * inv - 1.0;
        for (int x = 0; x < job->n; x++) {
            double cr = x * inv - 1.5;
            double zr = 0, zi = 0, tr = 0, ti = 0;
            int i = 0;
            while (i < ITERATIONS && tr + ti <= 4.0) {
                zi = 2.0 * zr * zi + ci;
                zr = tr - ti + cr;
                tr = zr * zr;
                ti = zi * zi;
                i++;
            }
            if (tr + ti <= 4.0) row[x / 8] |= (unsigned char)(0x80 >> (x % 8));
        }
    }
    return NULL;
}

static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    return t > 0 ? t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 200;
    int row_bytes = (n + 7) / 8, nt = threads();
    unsigned char *image = calloc((size_t)row_bytes * n, 1);
    pthread_t th[nt];
    Job jobs[nt];
    for (int t = 0; t < nt; t++) {
        jobs[t] = (Job){n, row_bytes, (int)((long)n * t / nt), (int)((long)n * (t + 1) / nt), image};
        pthread_create(&th[t], NULL, rows, &jobs[t]);
    }
    for (int t = 0; t < nt; t++) pthread_join(th[t], NULL);
    printf("P4\n%d %d\n", n, n);
    fwrite(image, 1, (size_t)row_bytes * n, stdout);
    free(image);
    return 0;
}
