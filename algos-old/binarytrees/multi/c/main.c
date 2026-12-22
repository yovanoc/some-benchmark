/* binary-trees, multithreaded, the plain algorithm of the multi-thread table (see multi/README.md):
 * the single-thread algorithm, the trees of each depth shared between BENCH_CPU POSIX threads
 * (contiguous blocks), created then joined for every depth; one malloc per node, as the single. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

typedef struct Node { struct Node *l, *r; } Node;
typedef struct { int depth; long count, check; } Job;

static Node *make(int d) {
    Node *n = malloc(sizeof *n);
    if (d > 0) { n->l = make(d - 1); n->r = make(d - 1); } else { n->l = n->r = NULL; }
    return n;
}
static long check(const Node *n) { return 1 + (n->l ? check(n->l) + check(n->r) : 0); }
static void del(Node *n) { if (n->l) { del(n->l); del(n->r); } free(n); }

static void *trees(void *arg) {
    Job *job = arg;
    job->check = 0;
    for (long i = 0; i < job->count; i++) { Node *t = make(job->depth); job->check += check(t); del(t); }
    return NULL;
}

static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    return t > 0 ? t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 21, minD = 4, maxD = n < minD + 2 ? minD + 2 : n, stretch = maxD + 1;
    int nt = threads();
    pthread_t th[nt];
    Job jobs[nt];
    Node *s = make(stretch);
    printf("stretch tree of depth %d\t check: %ld\n", stretch, check(s));
    del(s);
    Node *ll = make(maxD);
    for (int d = minD; d <= maxD; d += 2) {
        long it = 1L << (maxD - d + minD), c = 0;
        for (int t = 0; t < nt; t++) {
            jobs[t] = (Job){d, it * (t + 1) / nt - it * t / nt, 0};
            pthread_create(&th[t], NULL, trees, &jobs[t]);
        }
        for (int t = 0; t < nt; t++) { pthread_join(th[t], NULL); c += jobs[t].check; }
        printf("%ld\t trees of depth %d\t check: %ld\n", it, d, c);
    }
    printf("long lived tree of depth %d\t check: %ld\n", maxD, check(ll));
    del(ll);
    return 0;
}
