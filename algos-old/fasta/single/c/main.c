/* fasta, single-threaded, the plain algorithm of the single-thread table (see single/README.md): one
 * linear congruential generator stepped once per nucleotide, the nucleotide chosen by a linear
 * search in the cumulative probabilities, the lines of 60 written one by one through the buffered
 * stdout of the C library. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define IM 139968
#define IA 3877
#define IC 29573
#define LINE 60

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

static void random_fasta(const char *header, const char *symbols, const double *probabilities, int k, int count) {
    double cumulative[16];
    double sum = 0;
    for (int i = 0; i < k; i++) {
        sum += probabilities[i];
        cumulative[i] = sum;
    }
    fputs(header, stdout);
    char line[LINE + 1];
    while (count > 0) {
        int n = count < LINE ? count : LINE;
        for (int i = 0; i < n; i++) {
            double r = random_next();
            int j = 0;
            while (j < k - 1 && r >= cumulative[j]) j++;
            line[i] = symbols[j];
        }
        line[n] = '\n';
        fwrite(line, 1, n + 1, stdout);
        count -= n;
    }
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
