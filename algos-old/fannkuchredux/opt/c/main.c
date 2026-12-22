/* fannkuch-redux, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table, the
 * n! permutations, in the counting order of the single-thread program, cut into 16 blocks of
 * indices per thread and run by an OpenMP loop of BENCH_CPU threads (schedule dynamic); each block
 * rebuilds the generator state at its start (factorial number system). */
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

typedef struct { int n; long first, last; long checksum; int maxFlips; } Job;

static void *block(void *arg) {
    Job *job = arg;
    int n = job->n, perm[16], perm1[16], count[16], r = 1;
    long idx = job->first;
    job->checksum = 0;
    job->maxFlips = 0;
    if (job->first >= job->last) return NULL;
    for (int i = 0; i < n; i++) perm1[i] = i;
    long f = 1;
    for (int i = 1; i < n; i++) f *= i;              /* f = (n-1)! */
    for (int i = n - 1; i > 0; i--) {
        long d = idx / f;
        idx %= f;
        count[i] = i + 1 - (int)d;
        for (long s = 0; s < d; s++) {
            int p0 = perm1[0];
            for (int j = 0; j < i; j++) perm1[j] = perm1[j + 1];
            perm1[i] = p0;
        }
        f /= i;
    }
    for (long p = job->first;; p++) {
        for (int i = 0; i < n; i++) perm[i] = perm1[i];
        int flips = 0, k;
        while ((k = perm[0]) != 0) {
            int k2 = (k + 1) >> 1;
            for (int i = 0; i < k2; i++) { int tmp = perm[i]; perm[i] = perm[k - i]; perm[k - i] = tmp; }
            flips++;
        }
        if (flips > job->maxFlips) job->maxFlips = flips;
        job->checksum += p % 2 == 0 ? flips : -flips;
        if (p + 1 == job->last) return NULL;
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

static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    return t > 0 ? t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 11, nt = threads(), maxFlips = 0;
    long total = 1, checksum = 0;
    for (int i = 2; i <= n; i++) total *= i;
    long blocks = 16L * nt;
    #pragma omp parallel for num_threads(nt) schedule(dynamic, 1) reduction(+:checksum) reduction(max:maxFlips)
    for (long b = 0; b < blocks; b++) {
        Job job = {n, total * b / blocks, total * (b + 1) / blocks, 0, 0};
        block(&job);
        checksum += job.checksum;
        if (job.maxFlips > maxFlips) maxFlips = job.maxFlips;
    }
    printf("%ld\nPfannkuchen(%d) = %d\n", checksum, n, maxFlips);
    return 0;
}
