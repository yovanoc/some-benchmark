/* fasta, opt table (SPEC.md §5.4, annex A.4): the single program's algorithm and output (one
 * generator stepped once per nucleotide in output order, a linear search in the cumulative
 * probabilities), with standard threads in a free split (family 1). The random sequences go by
 * blocks of 16384 lines of 60, in a pipeline whose three stages run at once: one thread draws block
 * k+1, the main thread writes block k-1 in one fwrite to the buffered stdout, and every thread that
 * is free chooses the nucleotides of block k, taking the next run of 256 lines from an atomic
 * counter. The generator, sequential, sets the pace; in the multi program the search and the write
 * wait for it, here they run beside it. At most BENCH_CPU threads (pthreads), created then joined
 * for each block; with one, the stages run in turn on the main thread. The ALU repeat stays on the
 * main thread, line by line. */
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define IM 139968
#define IA 3877
#define IC 29573
#define LINE 60
#define BLOCK (16384 * LINE)
#define RUN_LINES 256

static const char ALU[] =
    "GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGG"
    "GAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGA"
    "CCAGCCTGGCCAACATGGTGAAACCCCGTCTCTACTAAAAAT"
    "ACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCA"
    "GCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAACCCGGG"
    "AGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCC"
    "AGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA";

static uint32_t seed = 42;

static double random_next(void) {
    seed = (seed * IA + IC) % IM;
    return (double)seed / IM;
}

static void repeat(const char *header, int count) {
    fputs(header, stdout);
    char line[LINE + 1];
    int pos = 0;
    while (count > 0) {
        int n = count < LINE ? count : LINE;
        for (int i = 0; i < n; i++) {
            line[i] = ALU[pos];
            pos = pos + 1 == (int)sizeof ALU - 1 ? 0 : pos + 1;
        }
        line[n] = '\n';
        fwrite(line, 1, n + 1, stdout);
        count -= n;
    }
}

static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    long p = sysconf(_SC_NPROCESSORS_ONLN);
    return t > 0 ? t : p > 0 ? (int)p : 1;
}

static void draw(double *r, int n) {
    for (int i = 0; i < n; i++) r[i] = random_next();
}

/* Block k: its m draws r and its text of L lines of 61 bytes, cut into runs of RUN_LINES lines that
 * the threads take one by one; next and next_m: where the drawing thread puts block k+1. */
typedef struct {
    const double *r;
    char *text;
    const double *cumulative;
    const char *symbols;
    int k, m, lines, runs;
    atomic_int taken;
    double *next;
    int next_m;
} Block;

static void *search(void *arg) {
    Block *b = arg;
    for (int run; (run = atomic_fetch_add_explicit(&b->taken, 1, memory_order_relaxed)) < b->runs;) {
        int last = (run + 1) * RUN_LINES < b->lines ? (run + 1) * RUN_LINES : b->lines;
        for (int l = run * RUN_LINES; l < last; l++) {
            int start = l * LINE, n = b->m - start < LINE ? b->m - start : LINE;
            char *line = b->text + l * (LINE + 1);
            for (int i = 0; i < n; i++) {
                double r = b->r[start + i];
                int j = 0;
                while (j < b->k - 1 && r >= b->cumulative[j]) j++;
                line[i] = b->symbols[j];
            }
            line[n] = '\n';
        }
    }
    return NULL;
}

static void *draw_then_search(void *arg) {
    Block *b = arg;
    draw(b->next, b->next_m);
    return search(b);
}

static void random_fasta(const char *header, const char *symbols, const double *probabilities, int k, int count, int nt) {
    double cumulative[16];
    double sum = 0;
    for (int i = 0; i < k; i++) {
        sum += probabilities[i];
        cumulative[i] = sum;
    }
    fputs(header, stdout);
    int size = count < BLOCK ? count : BLOCK, bytes = size + (size + LINE - 1) / LINE;
    double *r = malloc(sizeof(double) * size), *r_next = malloc(sizeof(double) * size);
    char *text = malloc(bytes), *text_prev = malloc(bytes);
    pthread_t th[nt];
    int prev = 0;
    draw(r, size);
    for (int start = 0; start < count;) {
        int m = count - start < BLOCK ? count - start : BLOCK, left = count - start - m;
        int nl = (m + LINE - 1) / LINE;
        Block b = {r, text, cumulative, symbols, k, m, nl, (nl + RUN_LINES - 1) / RUN_LINES, 0, r_next, left < BLOCK ? left : BLOCK};
        if (nt > 1) {
            if (pthread_create(&th[1], NULL, draw_then_search, &b) != 0) abort();
            for (int t = 2; t < nt; t++)
                if (pthread_create(&th[t], NULL, search, &b) != 0) abort();
        } else {
            draw(b.next, b.next_m);
        }
        fwrite(text_prev, 1, prev, stdout);
        search(&b);
        for (int t = 1; t < nt; t++) pthread_join(th[t], NULL);
        double *rt = r;
        r = r_next;
        r_next = rt;
        char *tt = text;
        text = text_prev;
        text_prev = tt;
        prev = m + nl;
        start += m;
    }
    fwrite(text_prev, 1, prev, stdout);
    free(r);
    free(r_next);
    free(text);
    free(text_prev);
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 1000;
    int nt = threads();
    static const double iub[] = {0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02,
                                 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02};
    static const double homo[] = {0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008};
    repeat(">ONE Homo sapiens alu\n", n * 2);
    random_fasta(">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY", iub, 15, n * 3, nt);
    random_fasta(">THREE Homo sapiens frequency\n", "acgt", homo, 4, n * 5, nt);
    return 0;
}
