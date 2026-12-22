/* binarytrees, single table (SPEC.md, annex A.2), on one thread. Perfect binary trees whose nodes
 * hold their two children and nothing else, one malloc per node, the node allocated before its
 * children, left then right. check counts the nodes recursively; each tree is freed node by node
 * (free) as soon as it is checked. A stretch tree of depth maxD + 1, then a long-lived tree of depth
 * maxD kept to the end, then 2^(maxD - d + minD) trees of each depth d = minD, minD + 2, ..., maxD. */
#include <stdio.h>
#include <stdlib.h>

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

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 21;
    int minD = 4, maxD = n > minD + 2 ? n : minD + 2, stretch = maxD + 1;

    Node *t = make(stretch);
    printf("stretch tree of depth %d\t check: %ld\n", stretch, check(t));
    release(t);

    Node *longLived = make(maxD);
    for (int d = minD; d <= maxD; d += 2) {
        long it = 1L << (maxD - d + minD), c = 0;
        for (long i = 0; i < it; i++) {
            t = make(d);
            c += check(t);
            release(t);
        }
        printf("%ld\t trees of depth %d\t check: %ld\n", it, d, c);
    }
    printf("long lived tree of depth %d\t check: %ld\n", maxD, check(longLived));
    release(longLived);
    return 0;
}
