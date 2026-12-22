/* k-nucleotide, multi table (SPEC.md, annex A.7): the algorithm of the single table, whose count of
 * each length k is split into T = BENCH_CPU contiguous blocks of positions, one standard thread per
 * block (pthread_create, then pthread_join, for every k), each counting into its own table; the
 * main thread then adds the occupied slots of tables 1..T-1, in slot order, into table 0.
 * The sequence THREE is read from standard input, each letter converted once to a code 0-3; the
 * key of every k-mer is recomputed at each position by a loop of k (key * 4 + code, 64 bits). The
 * hash table is the one the annex imposes, written here: open addressing, uint64 keys and uint32
 * counts in two arrays, capacity 1024 at first, multiplicative hash, linear probing, doubled when
 * more than half full. Prints the frequencies of the 1-mers and 2-mers, then for each of 5 motifs
 * its count and the number of keys of its table. */
#include <pthread.h>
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

static void count(const uint8_t *seq, int k, size_t first, size_t last, Table *t) {
    for (size_t i = first; i < last; i++) {
        uint64_t key = 0;
        for (int j = 0; j < k; j++) key = key * 4 + seq[i + j];
        table_add(t, key, 1);
    }
}

/* The number of k-mers of a sequence of len codes. */
static size_t positions(size_t len, int k) {
    return len >= (size_t)k ? len - k + 1 : 0;
}

/* BENCH_CPU when it holds a positive number, else the number of logical processors. */
static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    long n = sysconf(_SC_NPROCESSORS_ONLN);
    return t > 0 ? t : n > 0 ? (int)n : 1;
}

/* One block of positions, counted by one thread into its own table. */
typedef struct { const uint8_t *seq; int k; size_t first, last; Table table; } Job;

static void *run(void *arg) {
    Job *job = arg;
    table_init(&job->table, 10);
    count(job->seq, job->k, job->first, job->last, &job->table);
    return NULL;
}

static Table table_of(const uint8_t *seq, size_t len, int k, int nt) {
    size_t p = positions(len, k);
    pthread_t th[nt];
    Job *jobs = malloc(nt * sizeof *jobs);
    for (int t = 0; t < nt; t++) {
        jobs[t] = (Job){seq, k, p * t / nt, p * (t + 1) / nt, {0}};
        if (pthread_create(&th[t], NULL, run, &jobs[t]) != 0) {
            perror("pthread_create");
            exit(1);
        }
    }
    for (int t = 0; t < nt; t++) pthread_join(th[t], NULL);
    Table table = jobs[0].table;
    for (int t = 1; t < nt; t++) {
        Table *other = &jobs[t].table;
        for (size_t j = 0; j < (size_t)1 << other->bits; j++)
            if (other->counts[j] != 0) table_add(&table, other->keys[j], other->counts[j]);
        table_free(other);
    }
    free(jobs);
    return table;
}

typedef struct { uint64_t key; uint32_t count; } Entry;

/* By count, decreasing, then by key, increasing (the alphabetical order of the k-mers). */
static int by_count(const void *a, const void *b) {
    const Entry *x = a, *y = b;
    if (x->count != y->count) return x->count < y->count ? 1 : -1;
    return (x->key > y->key) - (x->key < y->key);
}

static void frequencies(const uint8_t *seq, size_t len, int k, int nt) {
    Table t = table_of(seq, len, k, nt);
    Entry *e = malloc(t.size * sizeof *e);
    size_t n = 0;
    for (size_t i = 0; i < (size_t)1 << t.bits; i++)
        if (t.counts[i] != 0) e[n++] = (Entry){t.keys[i], t.counts[i]};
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
    table_free(&t);
}

static void occurrences(const uint8_t *seq, size_t len, const char *motif, int nt) {
    int k = (int)strlen(motif);
    Table t = table_of(seq, len, k, nt);
    uint64_t key = 0;
    for (int j = 0; j < k; j++) key = key * 4 + code((unsigned char)motif[j]);
    printf("%u\t%s\t%zu\n", table_get(&t, key), motif, t.size);
    table_free(&t);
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
    static const char *const motifs[] = {"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"};
    int nt = threads();
    size_t len;
    uint8_t *seq = read_sequence(&len);
    frequencies(seq, len, 1, nt);
    frequencies(seq, len, 2, nt);
    for (int m = 0; m < 5; m++) occurrences(seq, len, motifs[m], nt);
    free(seq);
    return fflush(stdout) != 0;
}
