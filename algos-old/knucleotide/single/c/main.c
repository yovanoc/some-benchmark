/* k-nucleotide, single-threaded, the plain algorithm of the single-thread table (see
 * single/README.md): sequence THREE read from standard input; for each length k, every k-mer coded
 * on 2 bits per nucleotide in a 64-bit key (a loop of k at every position) and counted in the
 * hash table the README imposes, written here: open addressing, uint64 keys and uint32 counts in
 * two arrays, power-of-two capacity (1024 at first), multiplicative hash, linear probing, doubled
 * when more than half full. */
#include <ctype.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { uint64_t key; uint32_t count; } Entry;

/* A slot is empty when its count is 0: every key held has been counted at least once. */
typedef struct { uint64_t *keys; uint32_t *counts; int bits; size_t size; } Table;

static void table_init(Table *t, int bits) {
    t->bits = bits;
    t->size = 0;
    t->keys = malloc(sizeof(uint64_t) << bits);
    t->counts = calloc((size_t)1 << bits, sizeof(uint32_t));
}

static void table_free(Table *t) {
    free(t->keys);
    free(t->counts);
}

static size_t slot(const Table *t, uint64_t key) {
    return (size_t)((key * 0x9E3779B97F4A7C15ull) >> (64 - t->bits));
}

static void table_add(Table *t, uint64_t key, uint32_t n) {
    size_t mask = ((size_t)1 << t->bits) - 1, i = slot(t, key);
    while (t->counts[i] != 0) {
        if (t->keys[i] == key) {
            t->counts[i] += n;
            return;
        }
        i = (i + 1) & mask;
    }
    t->keys[i] = key;
    t->counts[i] = n;
    if (++t->size * 2 > mask + 1) {   /* more than half full: double, reinsert every entry */
        Table old = *t;
        table_init(t, old.bits + 1);
        for (size_t j = 0; j <= mask; j++)
            if (old.counts[j] != 0) table_add(t, old.keys[j], old.counts[j]);
        table_free(&old);
    }
}

static uint32_t table_get(const Table *t, uint64_t key) {
    size_t mask = ((size_t)1 << t->bits) - 1, i = slot(t, key);
    for (; t->counts[i] != 0; i = (i + 1) & mask)
        if (t->keys[i] == key) return t->counts[i];
    return 0;
}

static int code[256];

static void count(const unsigned char *seq, int k, size_t first, size_t last, Table *t) {
    for (size_t i = first; i < last; i++) {
        uint64_t key = 0;
        for (int j = 0; j < k; j++) key = key * 4 + (uint64_t)code[seq[i + j]];
        table_add(t, key, 1);
    }
}

static Table table_of(const unsigned char *seq, size_t len, int k) {
    Table t;
    table_init(&t, 10);
    if (len >= (size_t)k) count(seq, k, 0, len - k + 1, &t);
    return t;
}

static int by_count(const void *a, const void *b) {
    const Entry *x = a, *y = b;
    if (x->count != y->count) return x->count < y->count ? 1 : -1;
    return x->key < y->key ? -1 : x->key > y->key;
}

static void frequencies(const unsigned char *seq, size_t len, int k) {
    Table t = table_of(seq, len, k);
    Entry *e = malloc(t.size * sizeof(Entry));
    size_t n = 0;
    for (size_t i = 0; i < (size_t)1 << t.bits; i++)
        if (t.counts[i] != 0) e[n].key = t.keys[i], e[n++].count = t.counts[i];
    qsort(e, n, sizeof(Entry), by_count);
    double total = (double)(len - k + 1);
    for (size_t i = 0; i < n; i++) {
        char text[32];
        for (int j = 0; j < k; j++) text[j] = "ACGT"[(e[i].key >> (2 * (k - 1 - j))) & 3];
        text[k] = 0;
        printf("%s %.3f\n", text, 100.0 * e[i].count / total);
    }
    printf("\n");
    free(e);
    table_free(&t);
}

static void occurrences(const unsigned char *seq, size_t len, const char *motif) {
    int k = (int)strlen(motif);
    Table t = table_of(seq, len, k);
    uint64_t key = 0;
    for (int j = 0; j < k; j++) key = key * 4 + (uint64_t)code[(unsigned char)motif[j]];
    printf("%u\t%s\n", table_get(&t, key), motif);
    table_free(&t);
}

int main(void) {
    code['A'] = 0, code['C'] = 1, code['G'] = 2, code['T'] = 3;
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
