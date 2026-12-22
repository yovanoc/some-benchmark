/* k-nucleotide, opt table (SPEC.md, section 5.4 and annex A.7): the algorithm and the hash table of
 * the single table, with three families of section 5.4.
 * - Family 1, standard threads with a free split: the positions of each of the 7 tables (the
 *   frequencies of k = 1 and 2, then the 5 motifs) are cut into BENCH_CPU contiguous blocks, each
 *   counted into its own table. BENCH_CPU threads (pthread) take the 7 x BENCH_CPU blocks one by
 *   one from an atomic counter, the largest k first. The thread that finishes the last block of a
 *   table adds the occupied slots of its blocks 1..BENCH_CPU-1, in slot order, into block 0 (as
 *   the multi table does), while the other threads go on counting; the main thread then prints
 *   the 7 tables in order.
 * - Families 2 and 4: the counting loop is forced inline (always_inline) at a call with each k as
 *   a constant, so that the compiler specializes the loop of k of each table.
 * The sequence THREE is read from standard input, each letter converted once to a code 0-3; the
 * key of every k-mer is recomputed at each position by a loop of k (key * 4 + code, 64 bits). The
 * hash table is the one the annex imposes, written here: open addressing, uint64 keys and uint32
 * counts in two arrays, capacity 1024 at first, multiplicative hash, linear probing, doubled when
 * more than half full. */
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* A slot is empty when its count is 0: every key held has been counted at least once. */
typedef struct { uint64_t *keys; uint32_t *counts; int bits; size_t size; } Table;

static void table_init(Table *t, int bits) {
    t->keys = malloc(sizeof(uint64_t) << bits);
    t->counts = calloc((size_t)1 << bits, sizeof(uint32_t));
    t->bits = bits;
    t->size = 0;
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
    if (++t->size * 2 > mask + 1) { /* more than half full: double, reinsert every entry in slot order */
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

static uint8_t code(unsigned char c) {
    switch (c) {
    case 'A': case 'a': return 0;
    case 'C': case 'c': return 1;
    case 'G': case 'g': return 2;
    case 'T': case 't': return 3;
    }
    fprintf(stderr, "not a nucleotide: %c\n", c);
    exit(1);
}

static inline __attribute__((always_inline)) void count_k(const uint8_t *seq, int k, size_t first,
                                                          size_t last, Table *t) {
    for (size_t i = first; i < last; i++) {
        uint64_t key = 0;
        for (int j = 0; j < k; j++) key = key * 4 + seq[i + j];
        table_add(t, key, 1);
    }
}

static void count(const uint8_t *seq, int k, size_t first, size_t last, Table *t) {
    switch (k) {
    case 1: count_k(seq, 1, first, last, t); break;
    case 2: count_k(seq, 2, first, last, t); break;
    case 3: count_k(seq, 3, first, last, t); break;
    case 4: count_k(seq, 4, first, last, t); break;
    case 6: count_k(seq, 6, first, last, t); break;
    case 12: count_k(seq, 12, first, last, t); break;
    case 18: count_k(seq, 18, first, last, t); break;
    default: abort();
    }
}

/* The number of k-mers of a sequence of len codes. */
static size_t positions(size_t len, int k) {
    return len >= (size_t)k ? len - k + 1 : 0;
}

typedef struct { uint64_t key; uint32_t count; } Entry;

/* By count, decreasing, then by key, increasing (the alphabetical order of the k-mers). */
static int by_count(const void *a, const void *b) {
    const Entry *x = a, *y = b;
    if (x->count != y->count) return x->count < y->count ? 1 : -1;
    return (x->key > y->key) - (x->key < y->key);
}

static void frequencies(const Table *t, size_t len, int k) {
    Entry *e = malloc(t->size * sizeof *e);
    size_t n = 0;
    for (size_t i = 0; i < (size_t)1 << t->bits; i++)
        if (t->counts[i] != 0) e[n++] = (Entry){t->keys[i], t->counts[i]};
    qsort(e, n, sizeof *e, by_count);
    double total = (double)positions(len, k);
    for (size_t i = 0; i < n; i++) {
        char text[32];
        for (int j = 0; j < k; j++) text[j] = "ACGT"[(e[i].key >> (2 * (k - 1 - j))) & 3];
        text[k] = 0;
        printf("%s %.3f\n", text, 100.0 * e[i].count / total);
    }
    printf("\n");
    free(e);
}

static void occurrences(const Table *t, const char *motif) {
    uint64_t key = 0;
    for (const char *c = motif; *c; c++) key = key * 4 + code((unsigned char)*c);
    printf("%u\t%s\t%zu\n", table_get(t, key), motif, t->size);
}

/* BENCH_CPU when it holds a positive number, else the number of logical processors. */
static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    long n = sysconf(_SC_NPROCESSORS_ONLN);
    return t > 0 ? t : n > 0 ? (int)n : 1;
}

/* The 7 tables in output order, with their length k. */
static const char *const motifs[5] = {"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"};
static const int task_k[7] = {1, 2, 3, 4, 6, 12, 18};

static const uint8_t *seq;
static size_t len;
static int nt;
static Table *blocks;            /* block b of table task: blocks[task * nt + b]; block 0 gets the merge */
static atomic_int blocks_left[7]; /* blocks of each table not counted yet */
static atomic_int next_block;    /* the next block to count, in the order: largest k first */

static void *worker(void *arg) {
    (void)arg;
    for (int n; (n = atomic_fetch_add_explicit(&next_block, 1, memory_order_relaxed)) < 7 * nt;) {
        int task = 6 - n / nt, b = n % nt, k = task_k[task];
        size_t p = positions(len, k);
        Table *t = &blocks[task * nt + b];
        table_init(t, 10);
        count(seq, k, p * b / nt, p * (b + 1) / nt, t);
        /* acq_rel: the thread of the last block sees the tables stored by the others */
        if (atomic_fetch_sub_explicit(&blocks_left[task], 1, memory_order_acq_rel) > 1) continue;
        for (int o = 1; o < nt; o++) {
            Table *other = &blocks[task * nt + o];
            for (size_t j = 0; j < (size_t)1 << other->bits; j++)
                if (other->counts[j] != 0) table_add(&blocks[task * nt], other->keys[j], other->counts[j]);
            table_free(other);
        }
    }
    return NULL;
}

/* The lines after the one that starts with ">THREE", up to the next '>' line, as codes 0-3. */
static uint8_t *read_sequence(size_t *len) {
    size_t size = 0, cap = 1 << 16;
    char *in = malloc(cap);
    for (size_t n; (n = fread(in + size, 1, cap - size, stdin)) > 0;) {
        size += n;
        if (size == cap) in = realloc(in, cap *= 2);
    }
    if (ferror(stdin)) {
        perror("stdin");
        exit(1);
    }
    uint8_t *seq = malloc(size + 1);
    size_t n = 0;
    int inside = 0;
    for (size_t pos = 0; pos < size;) {
        char *nl = memchr(in + pos, '\n', size - pos);
        size_t end = nl ? (size_t)(nl - in) : size;
        if (in[pos] == '>') {
            if (inside) break;
            inside = end - pos >= 6 && memcmp(in + pos, ">THREE", 6) == 0;
        } else if (inside) {
            for (size_t i = pos; i < end; i++) seq[n++] = code((unsigned char)in[i]);
        }
        pos = end + 1;
    }
    free(in);
    *len = n;
    return seq;
}

int main(void) {
    nt = threads();
    seq = read_sequence(&len);
    blocks = malloc(7 * nt * sizeof *blocks);
    for (int task = 0; task < 7; task++) atomic_init(&blocks_left[task], nt);
    pthread_t th[nt];
    for (int t = 0; t < nt; t++) {
        if (pthread_create(&th[t], NULL, worker, NULL) != 0) {
            perror("pthread_create");
            exit(1);
        }
    }
    for (int t = 0; t < nt; t++) pthread_join(th[t], NULL);
    for (int task = 0; task < 7; task++) {
        Table *t = &blocks[task * nt];
        if (task < 2) frequencies(t, len, task_k[task]);
        else occurrences(t, motifs[task - 2]);
        table_free(t);
    }
    free(blocks);
    free((void *)seq);
    return fflush(stdout) != 0;
}
