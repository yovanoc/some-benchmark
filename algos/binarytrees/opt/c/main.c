/* binarytrees, opt table (SPEC.md §5.4): the single's algorithm and trees (nodes holding their two
 * children and nothing else, the node allocated before its children, left then right, each tree
 * freed as soon as it is checked), with two families:
 * - 1, parallelism: T POSIX threads, the main thread among them, take tasks one by one from an
 *   atomic counter: the stretch tree, then blocks of about it / 8T trees of each depth, deepest
 *   first. The main thread first makes and checks the long-lived tree, kept to the end.
 * - 7, arenas: each thread allocates its nodes in its own obstack of the glibc, whose first chunk
 *   holds a stretch tree, and frees each tree at once, obstack_free back to its root; the long-lived
 *   tree stays at the bottom of the main thread's obstack. The chunks are given back at exit.
 * T = BENCH_CPU, else the number of logical processors. */
#include <obstack.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

typedef struct Node {
    struct Node *left, *right;
} Node;

#define obstack_chunk_alloc malloc
#define obstack_chunk_free free

static Node *make(struct obstack *ob, int d) {
    Node *n = obstack_alloc(ob, sizeof *n);
    if (d > 0) {
        n->left = make(ob, d - 1);
        n->right = make(ob, d - 1);
    } else {
        n->left = n->right = NULL;
    }
    return n;
}

static long check(const Node *n) {
    return n->left ? 1 + check(n->left) + check(n->right) : 1;
}

typedef struct {
    int d;
    long count;
    int slot; /* 0: the stretch tree; 1 + k: the trees of depth minD + 2k */
} Task;

static Task *tasks;
static long ntasks, chunk;
static atomic_long next, *sums;

static void work(struct obstack *ob) {
    long i;
    while ((i = atomic_fetch_add_explicit(&next, 1, memory_order_relaxed)) < ntasks) {
        long c = 0;
        for (long j = 0; j < tasks[i].count; j++) {
            Node *t = make(ob, tasks[i].d);
            c += check(t);
            obstack_free(ob, t);
        }
        atomic_fetch_add_explicit(&sums[tasks[i].slot], c, memory_order_relaxed);
    }
}

static void *worker(void *unused) {
    struct obstack ob;
    obstack_begin(&ob, chunk);
    work(&ob);
    return unused;
}

static void add(int d, long count, int slot) {
    tasks = realloc(tasks, (ntasks + 1) * sizeof *tasks);
    tasks[ntasks++] = (Task){d, count, slot};
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 21;
    const char *cpu = getenv("BENCH_CPU");
    long nt = cpu ? atol(cpu) : 0;
    if (nt <= 0) nt = sysconf(_SC_NPROCESSORS_ONLN);
    int minD = 4, maxD = n > minD + 2 ? n : minD + 2, stretch = maxD + 1, nd = (maxD - minD) / 2 + 1;

    add(stretch, 1, 0);
    for (int k = nd - 1; k >= 0; k--) {
        int d = minD + 2 * k;
        long it = 1L << (maxD - d + minD), size = it / (8 * nt) > 0 ? it / (8 * nt) : 1;
        for (long done = 0; done < it; done += size) add(d, it - done < size ? it - done : size, 1 + k);
    }
    sums = calloc(1 + nd, sizeof *sums);
    /* Room for a stretch tree, or for the long-lived tree and one more, in the first chunk; at
     * most 1 GiB, as glibc's obstack sizes are ints (bigger trees take several chunks). */
    chunk = (2L << stretch) * sizeof(Node);
    if (chunk > 1L << 30) chunk = 1L << 30;

    pthread_t *threads = malloc(nt * sizeof *threads);
    for (long k = 1; k < nt; k++) {
        if (pthread_create(&threads[k], NULL, worker, NULL) != 0) {
            fputs("pthread_create failed\n", stderr);
            return 1;
        }
    }
    struct obstack ob;
    obstack_begin(&ob, chunk);
    Node *longLived = make(&ob, maxD);
    long longLivedCheck = check(longLived);
    work(&ob);
    for (long k = 1; k < nt; k++) pthread_join(threads[k], NULL);

    printf("stretch tree of depth %d\t check: %ld\n", stretch, atomic_load(&sums[0]));
    for (int k = 0; k < nd; k++) {
        int d = minD + 2 * k;
        printf("%ld\t trees of depth %d\t check: %ld\n", 1L << (maxD - d + minD), d, atomic_load(&sums[1 + k]));
    }
    printf("long lived tree of depth %d\t check: %ld\n", maxD, longLivedCheck);
    obstack_free(&ob, longLived);
    free(threads);
    free(sums);
    free(tasks);
    return 0;
}
