/* binary-trees, optimized table (see SPEC.md, section 5.4): the single-thread algorithm, with
 * - the trees of every depth spread over BENCH_CPU OpenMP threads in dynamic chunks;
 * - the nodes of each tree allocated in an obstack of the glibc (one per thread), freed as a
 *   whole once the tree is checked (obstack_free back to its first node). */
#include <obstack.h>
#include <omp.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define obstack_chunk_alloc malloc
#define obstack_chunk_free free

typedef struct Node { struct Node *l, *r; } Node;

static Node *make(struct obstack *ob, int d) {
    Node *n = obstack_alloc(ob, sizeof *n);
    if (d > 0) { n->l = make(ob, d - 1); n->r = make(ob, d - 1); } else { n->l = n->r = NULL; }
    return n;
}
static long check(const Node *n) { return 1 + (n->l ? check(n->l) + check(n->r) : 0); }

static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    return t > 0 ? t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 21, minD = 4, maxD = n < minD + 2 ? minD + 2 : n, stretch = maxD + 1;
    int nt = threads(), nd = (maxD - minD) / 2 + 1;
    struct obstack main_ob;
    obstack_init(&main_ob);
    obstack_chunk_size(&main_ob) = 1 << 20;
    Node *s = make(&main_ob, stretch);
    printf("stretch tree of depth %d\t check: %ld\n", stretch, check(s));
    obstack_free(&main_ob, s);
    Node *ll = make(&main_ob, maxD);
    /* Chunks of trees of every depth, handed out dynamically. */
    long nchunks = 0;
    long *cdepth = NULL, *ccount = NULL;
    for (int k = 0; k < nd; k++) {
        int d = minD + 2 * k;
        long it = 1L << (maxD - d + minD), cs = it / (8L * nt);
        if (cs < 1) cs = 1;
        for (long done = 0; done < it; done += cs) {
            cdepth = realloc(cdepth, (nchunks + 1) * sizeof *cdepth);
            ccount = realloc(ccount, (nchunks + 1) * sizeof *ccount);
            cdepth[nchunks] = k;
            ccount[nchunks] = it - done < cs ? it - done : cs;
            nchunks++;
        }
    }
    long checks[nd];
    for (int k = 0; k < nd; k++) checks[k] = 0;
    #pragma omp parallel num_threads(nt)
    {
        struct obstack ob;
        obstack_init(&ob);
        obstack_chunk_size(&ob) = 1 << 20;
        long local[nd];
        for (int k = 0; k < nd; k++) local[k] = 0;
        #pragma omp for schedule(dynamic, 1)
        for (long i = 0; i < nchunks; i++) {
            int d = minD + 2 * (int)cdepth[i];
            for (long j = 0; j < ccount[i]; j++) {
                Node *t = make(&ob, d);
                local[cdepth[i]] += check(t);
                obstack_free(&ob, t);
            }
        }
        #pragma omp critical
        for (int k = 0; k < nd; k++) checks[k] += local[k];
        obstack_free(&ob, NULL);
    }
    for (int k = 0; k < nd; k++) {
        int d = minD + 2 * k;
        printf("%ld\t trees of depth %d\t check: %ld\n", 1L << (maxD - d + minD), d, checks[k]);
    }
    printf("long lived tree of depth %d\t check: %ld\n", maxD, check(ll));
    obstack_free(&main_ob, NULL);
    free(cdepth); free(ccount);
    return 0;
}
