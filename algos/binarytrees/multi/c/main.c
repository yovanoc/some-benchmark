/* binarytrees, multi table (SPEC.md, annex A.2): the single's algorithm and trees (one malloc per
 * node, the node before its children, each tree freed node by node as soon as it is checked). The
 * stretch tree and the long-lived tree are made on the main thread; the 2^(maxD - d + minD) trees of
 * each depth are split into T contiguous static blocks, thread t making it*(t+1)/T - it*t/T of them,
 * on T POSIX threads created then joined at every depth. T = BENCH_CPU, else the number of logical
 * processors. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

typedef struct Node {
    struct Node *left, *right;
} Node;

static Node *make(int d) {
    Node *n = malloc(sizeof *n);
    if (d > 0) {
        n->left = make(d - 1);
        n->right = make(d - 1);
    } else {
        n->left = n->right = NULL;
    }
    return n;
}

static long check(const Node *n) {
    return n->left ? 1 + check(n->left) + check(n->right) : 1;
}

static void release(Node *n) {
    if (n->left) {
        release(n->left);
        release(n->right);
    }
    free(n);
}

typedef struct {
    int d;
    long count, check;
} Block;

static void *trees(void *arg) {
    Block *b = arg;
    long c = 0;
    for (long i = 0; i < b->count; i++) {
        Node *t = make(b->d);
        c += check(t);
        release(t);
    }
    b->check = c;
    return NULL;
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 21;
    const char *cpu = getenv("BENCH_CPU");
    long nt = cpu ? atol(cpu) : 0;
    if (nt <= 0) nt = sysconf(_SC_NPROCESSORS_ONLN);
    int minD = 4, maxD = n > minD + 2 ? n : minD + 2, stretch = maxD + 1;
    pthread_t *threads = malloc(nt * sizeof *threads);
    Block *blocks = malloc(nt * sizeof *blocks);

    Node *t = make(stretch);
    printf("stretch tree of depth %d\t check: %ld\n", stretch, check(t));
    release(t);

    Node *longLived = make(maxD);
    for (int d = minD; d <= maxD; d += 2) {
        long it = 1L << (maxD - d + minD), c = 0;
        for (long k = 0; k < nt; k++) {
            blocks[k] = (Block){d, it * (k + 1) / nt - it * k / nt, 0};
            if (pthread_create(&threads[k], NULL, trees, &blocks[k]) != 0) {
                fputs("pthread_create failed\n", stderr);
                return 1;
            }
        }
        for (long k = 0; k < nt; k++) {
            pthread_join(threads[k], NULL);
            c += blocks[k].check;
        }
        printf("%ld\t trees of depth %d\t check: %ld\n", it, d, c);
    }
    printf("long lived tree of depth %d\t check: %ld\n", maxD, check(longLived));
    release(longLived);
    free(blocks);
    free(threads);
    return 0;
}
