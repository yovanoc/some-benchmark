/* fasta, single table (SPEC.md, annex A.4): the ALU sequence repeated over 2n nucleotides, then 3n
 * and 5n nucleotides drawn from the IUB and HOMO probabilities. One linear congruential generator
 * (seed 42), stepped once per nucleotide in output order and divided by IM in double; the nucleotide
 * is the first symbol whose cumulative probability exceeds the draw, found by a linear search. Lines
 * of 60, each written in one fwrite to the buffered stdout of the C library, on one thread. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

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
