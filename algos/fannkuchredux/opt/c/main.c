/* fannkuch-redux, opt table (SPEC.md §5.4, annex A.3): a copy of the multi program, as §5.4
 * allows when no family gains 3 %; the trials and their measurements are in JOURNAL.md. Blocks
 * of permutations taken one by one from an atomic counter (family 1) took 1.015 × the multi's
 * time on the bench machine: every permutation costs about the same, so the multi's static
 * split is already balanced. n is read at run time (family 2), the arrays are already local
 * values of a primitive type (families 3, 5 and 6), and nothing is allocated per permutation
 * (family 7). The multi's description follows.
 */
/* fannkuch-redux, multi table (SPEC.md, annex A.3): the single's algorithm, with the n! permutations
 * numbered in its counting order and split into T = BENCH_CPU contiguous blocks of indices
 * [n!*t/T, n!*(t+1)/T) (64-bit bounds), one POSIX thread per block (pthread_create), created once
 * and joined. Each thread rebuilds the generator state at the first index of its block (factorial
 * number system), then flips each permutation element by element as the single does; the sign of a
 * permutation's flips in the checksum follows its global index. The checksums are added and the
 * maximums combined on the main thread. */
#include <inttypes.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

typedef struct { int64_t checksum; int maxFlips; } Result;

/* bloc(first, last) of the annex: the permutations of indices first .. last-1. */
static Result block(int n, int64_t first, int64_t last) {
    Result res = {0, 0};
    if (first >= last) return res;
    int perm[16], perm1[16], count[16];
    for (int i = 0; i < n; i++) perm1[i] = i;
    int64_t idx = first, f = 1;
    for (int i = 2; i < n; i++) f *= i;
    for (int i = n - 1; i >= 1; i--) {
        int64_t d = idx / f;
        idx %= f;
        count[i] = i + 1 - (int)d;
        for (int64_t s = 0; s < d; s++) {
            int p0 = perm1[0];
            for (int j = 0; j < i; j++) perm1[j] = perm1[j + 1];
            perm1[i] = p0;
        }
        f /= i;
    }
    int r = 1;
    for (int64_t p = first;; p++) {
        for (int i = 0; i < n; i++) perm[i] = perm1[i];
        int flips = 0, k;
        while ((k = perm[0]) != 0) {
            for (int i = 0; i < (k + 1) / 2; i++) { int t = perm[i]; perm[i] = perm[k - i]; perm[k - i] = t; }
            flips++;
        }
        if (flips > res.maxFlips) res.maxFlips = flips;
        res.checksum += p % 2 == 0 ? flips : -flips;
        if (p + 1 == last) return res;
        for (;;) {
            int p0 = perm1[0];
            for (int i = 0; i < r; i++) perm1[i] = perm1[i + 1];
            perm1[r] = p0;
            if (--count[r] > 0) break;
            r++;
        }
        while (r != 1) { count[r - 1] = r; r--; }
    }
}

typedef struct { pthread_t thread; int n; int64_t first, last; Result res; } Job;

static void *run(void *arg) {
    Job *job = arg;
    job->res = block(job->n, job->first, job->last);
    return NULL;
}

/* T of the annex: BENCH_CPU when it holds a positive integer, else the logical processors. */
static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    char *end;
    long t = e ? strtol(e, &end, 10) : 0;
    return t > 0 && *end == '\0' ? (int)t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 11, nt = threads(), maxFlips = 0;
    int64_t total = 1, checksum = 0;
    for (int i = 2; i <= n; i++) total *= i;
    Job *jobs = calloc(nt, sizeof *jobs);
    for (int t = 0; t < nt; t++) {
        jobs[t].n = n;
        jobs[t].first = total * t / nt;
        jobs[t].last = total * (t + 1) / nt;
        if (pthread_create(&jobs[t].thread, NULL, run, &jobs[t]) != 0) {
            fprintf(stderr, "pthread_create failed\n");
            return 1;
        }
    }
    for (int t = 0; t < nt; t++) {
        pthread_join(jobs[t].thread, NULL);
        checksum += jobs[t].res.checksum;
        if (jobs[t].res.maxFlips > maxFlips) maxFlips = jobs[t].res.maxFlips;
    }
    printf("%" PRId64 "\nPfannkuchen(%d) = %d\n", checksum, n, maxFlips);
    return 0;
}
