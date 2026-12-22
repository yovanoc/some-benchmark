/* k-nucleotide, table eco-multi (see eco-multi/README.md), on one thread: POSIX <search.h> holds a
 * single table per process, so the counting cannot be shared between threads (hsearch_r is a GNU
 * extension). The program of eco-single (see eco-single/README.md): sequence THREE read
 * from standard input; for each length k, every k-mer counted in a hash table. The hash table is
 * the one of the platform standard, POSIX <search.h> (hcreate, hsearch): its keys are strings, so
 * the key of a position is its k-mer text (a copy of k characters); it holds one table per process,
 * sized at creation, and has no iteration, so the program keeps the list of the keys it inserts. */
#include <ctype.h>
#include <search.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { char *key; intptr_t count; } Entry;

/* The table of length k: hcreate sized for every distinct k-mer, the inserted keys in keys[]. */
typedef struct { char **keys; size_t n; } Table;

static void table_of(const unsigned char *seq, size_t len, int k, Table *t) {
    size_t positions = len >= (size_t)k ? len - k + 1 : 0;
    size_t distinct = k < 16 ? (size_t)1 << (2 * k) : positions; /* at most 4^k k-mers */
    if (distinct > positions) distinct = positions;
    if (!hcreate(distinct + distinct / 4 + 1)) abort();
    t->keys = malloc((distinct + 1) * sizeof(char *));
    t->n = 0;
    char key[32];
    key[k] = 0;
    for (size_t i = 0; i < positions; i++) {
        for (int j = 0; j < k; j++) key[j] = (char)seq[i + j];
        ENTRY *e = hsearch((ENTRY){.key = key}, FIND);
        if (e) {
            e->data = (void *)((intptr_t)e->data + 1);
        } else {
            char *copy = strdup(key);
            if (!hsearch((ENTRY){.key = copy, .data = (void *)1}, ENTER)) abort();
            t->keys[t->n++] = copy;
        }
    }
}

static intptr_t table_get(const char *key) {
    ENTRY *e = hsearch((ENTRY){.key = (char *)key}, FIND);
    return e ? (intptr_t)e->data : 0;
}

static void table_free(Table *t) {
    hdestroy(); /* frees the keys on macOS and the BSDs, not in glibc */
#ifdef __GLIBC__
    for (size_t i = 0; i < t->n; i++) free(t->keys[i]);
#endif
    free(t->keys);
}

static int by_count(const void *a, const void *b) {
    const Entry *x = a, *y = b;
    if (x->count != y->count) return x->count < y->count ? 1 : -1;
    return strcmp(x->key, y->key); /* A < C < G < T: alphabetical order */
}

static void frequencies(const unsigned char *seq, size_t len, int k) {
    Table t;
    table_of(seq, len, k, &t);
    Entry *e = malloc((t.n + 1) * sizeof(Entry));
    for (size_t i = 0; i < t.n; i++) e[i] = (Entry){t.keys[i], table_get(t.keys[i])};
    qsort(e, t.n, sizeof(Entry), by_count);
    double total = (double)(len - k + 1);
    for (size_t i = 0; i < t.n; i++) printf("%s %.3f\n", e[i].key, 100.0 * e[i].count / total);
    printf("\n");
    free(e);
    table_free(&t);
}

static void occurrences(const unsigned char *seq, size_t len, const char *motif) {
    Table t;
    table_of(seq, len, (int)strlen(motif), &t);
    printf("%ld\t%s\n", (long)table_get(motif), motif);
    table_free(&t);
}

int main(void) {
    size_t size = 0, cap = 1 << 16;
    unsigned char *in = malloc(cap);
    for (size_t n; (n = fread(in + size, 1, cap - size, stdin)) > 0;) {
        size += n;
        if (size == cap) in = realloc(in, cap *= 2);
    }
    unsigned char *seq = malloc(size + 1);
    size_t len = 0;
    int inside = 0;
    for (size_t pos = 0; pos < size;) {
        unsigned char *nl = memchr(in + pos, '\n', size - pos);
        size_t end = nl ? (size_t)(nl - in) : size;
        if (in[pos] == '>') {
            if (inside) break;
            inside = end - pos >= 6 && memcmp(in + pos, ">THREE", 6) == 0;
        } else if (inside) {
            for (size_t i = pos; i < end; i++) seq[len++] = (unsigned char)toupper(in[i]);
        }
        pos = end + 1;
    }
    frequencies(seq, len, 1);
    frequencies(seq, len, 2);
    const char *motifs[] = {"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"};
    for (int m = 0; m < 5; m++) occurrences(seq, len, motifs[m]);
    return 0;
}
