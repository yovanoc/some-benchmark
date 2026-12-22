#include <stdio.h>
#include <stdlib.h>
typedef struct Node { struct Node *l, *r; } Node;
static Node *make(int d) {
    Node *n = malloc(sizeof *n);
    if (d > 0) { n->l = make(d - 1); n->r = make(d - 1); } else { n->l = n->r = NULL; }
    return n;
}
static long check(const Node *n) { return 1 + (n->l ? check(n->l) + check(n->r) : 0); }
static void del(Node *n) { if (n->l) { del(n->l); del(n->r); } free(n); }
int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 21, minD = 4, maxD = n < minD + 2 ? minD + 2 : n, stretch = maxD + 1;
    Node *s = make(stretch);
    printf("stretch tree of depth %d\t check: %ld\n", stretch, check(s));
    del(s);
    Node *ll = make(maxD);
    for (int d = minD; d <= maxD; d += 2) {
        long it = 1L << (maxD - d + minD), c = 0;
        for (long i = 0; i < it; i++) { Node *t = make(d); c += check(t); del(t); }
        printf("%ld\t trees of depth %d\t check: %ld\n", it, d, c);
    }
    printf("long lived tree of depth %d\t check: %ld\n", maxD, check(ll));
    del(ll);
    return 0;
}
