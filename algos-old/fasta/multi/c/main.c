/* fasta, multithreaded, the plain algorithm of the multi-thread table (see multi/README.md): the
 * single-thread algorithm by blocks of 1024 lines; for each block the main thread steps the linear
 * congruential generator once per nucleotide, BENCH_CPU threads (contiguous runs of lines, created
 * then joined for every block) choose the nucleotides by the linear search of the single program,
 * then the main thread writes the block. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define IM 139968
#define IA 3877
#define IC 29573
#define LINE 60
#define BLOCK_LINES 1024

static const char ALU[] =
    "GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGG"
    "GAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGA"
    "CCAGCCTGGCCAACATGGTGAAACCCCGTCTCTACTAAAAAT"
    "ACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCA"
    "GCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAACCCGGG"
    "AGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCC"
    "AGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA";

static unsigned seed = 42;

static double random_next(void) {
    seed = (seed * IA + IC) % IM;
    return (double)seed / IM;
}

static void repeat(const char *header, int count) {
    fputs(header, stdout);
    char line[LINE + 1];
    int len = (int)strlen(ALU), pos = 0;
    while (count > 0) {
        int n = count < LINE ? count : LINE;
        for (int i = 0; i < n; i++) {
            line[i] = ALU[pos];
            pos = pos + 1 == len ? 0 : pos + 1;
        }
        line[n] = '\n';
        fwrite(line, 1, n + 1, stdout);
        count -= n;
    }
}

typedef struct { const double *r; char *out; const double *cumulative; const char *symbols; int k, m, first, last; } Job;

static void *lines(void *arg) {
    Job *job = arg;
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

static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    return t > 0 ? t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

static void random_fasta(const char *header, const char *symbols, const double *probabilities, int k, int count) {
    double cumulative[16];
    double sum = 0;
    for (int i = 0; i < k; i++) {
        sum += probabilities[i];
        cumulative[i] = sum;
    }
    fputs(header, stdout);
    int nt = threads();
    double *r = malloc(sizeof(double) * BLOCK_LINES * LINE);
    char *out = malloc(BLOCK_LINES * (LINE + 1));
    pthread_t th[nt];
    Job jobs[nt];
    while (count > 0) {
        int m = count < BLOCK_LINES * LINE ? count : BLOCK_LINES * LINE;
        int nl = (m + LINE - 1) / LINE;
        for (int i = 0; i < m; i++) r[i] = random_next();
        for (int t = 0; t < nt; t++) {
            jobs[t] = (Job){r, out, cumulative, symbols, k, m, nl * t / nt, nl * (t + 1) / nt};
            pthread_create(&th[t], NULL, lines, &jobs[t]);
        }
        for (int t = 0; t < nt; t++) pthread_join(th[t], NULL);
        fwrite(out, 1, m + nl, stdout);
        count -= m;
    }
    free(r);
    free(out);
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 1000;
    static const double iub[] = {0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02,
                                 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02};
    static const double homo[] = {0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008};
    repeat(">ONE Homo sapiens alu\n", n * 2);
    random_fasta(">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY", iub, 15, n * 3);
    random_fasta(">THREE Homo sapiens frequency\n", "acgt", homo, 4, n * 5);
    return 0;
}
