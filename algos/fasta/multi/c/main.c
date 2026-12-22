/* fasta, multi table (SPEC.md, annex A.4): the single program's algorithm, with the random
 * sequences in blocks of B = 16384 lines of 60. For each block the main thread steps the one
 * generator once per nucleotide, in order; then T threads (BENCH_CPU, created with pthread_create
 * then joined for each block) each choose the nucleotides of a contiguous run of lines, L*t/T to
 * L*(t+1)/T, by the single's linear search into the block buffer; then the main thread writes the
 * block in one fwrite to the buffered stdout. The ALU repeat stays on the main thread, line by line. */
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define IM 139968
#define IA 3877
#define IC 29573
#define LINE 60
#define BLOCK_LINES 16384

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

/* The lines first to last of a block of m draws r: their nucleotides at byte 61*l of out. */
typedef struct { const double *r; char *out; const double *cumulative; const char *symbols; int k, m, first, last; } Job;

static void *lines(void *arg) {
    const Job *job = arg;
    for (int l = job->first; l < job->last; l++) {
        int start = l * LINE, n = job->m - start < LINE ? job->m - start : LINE;
        char *line = job->out + l * (LINE + 1);
        for (int i = 0; i < n; i++) {
            double r = job->r[start + i];
            int j = 0;
            while (j < job->k - 1 && r >= job->cumulative[j]) j++;
            line[i] = job->symbols[j];
        }
        line[n] = '\n';
    }
    return NULL;
}

static void random_fasta(const char *header, const char *symbols, const double *probabilities, int k, int count, int nt) {
    double cumulative[16];
    double sum = 0;
    for (int i = 0; i < k; i++) {
        sum += probabilities[i];
        cumulative[i] = sum;
    }
    fputs(header, stdout);
    double *r = malloc(sizeof(double) * BLOCK_LINES * LINE);
    char *block = malloc(BLOCK_LINES * (LINE + 1));
    pthread_t th[nt];
    Job jobs[nt];
    while (count > 0) {
        int m = count < BLOCK_LINES * LINE ? count : BLOCK_LINES * LINE;
        int nl = (m + LINE - 1) / LINE;
        for (int i = 0; i < m; i++) r[i] = random_next();
        for (int t = 0; t < nt; t++) {
            jobs[t] = (Job){r, block, cumulative, symbols, k, m, nl * t / nt, nl * (t + 1) / nt};
            if (pthread_create(&th[t], NULL, lines, &jobs[t]) != 0) abort();
        }
        for (int t = 0; t < nt; t++) pthread_join(th[t], NULL);
        fwrite(block, 1, m + nl, stdout);
        count -= m;
    }
    free(r);
    free(block);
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
