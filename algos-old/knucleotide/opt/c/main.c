/* k-nucleotide, optimized table (see SPEC.md, section 5.4): the plain algorithm of the single-thread table
 * (single/README.md) on standard threads with a free split. The positions of each of the 7 tasks
 * (2 frequency tables, 5 motifs) are cut into BENCH_CPU blocks, each counted into its own table;
 * all 7 x BENCH_CPU blocks are taken one by one from an atomic counter, the largest k first. Then
 * the 7 tasks are taken one by one, the largest k first: each adds its block tables into a
 * complete table and writes its lines into its own buffer, printed in order.
 * The hash table is the one single/README.md imposes, written here: open addressing, uint64 keys and uint32 counts in
 * two arrays, power-of-two capacity (1024 at first), multiplicative hash, linear probing, doubled
 * when more than half full. */
#include <ctype.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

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

static int by_count(const void *a, const void *b) {
    const Entry *x = a, *y = b;
    if (x->count != y->count) return x->count < y->count ? 1 : -1;
    return x->key < y->key ? -1 : x->key > y->key;
}

static void frequencies(FILE *out, Table t, size_t len, int k) {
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
        fprintf(out, "%s %.3f\n", text, 100.0 * e[i].count / total);
    }
    fprintf(out, "\n");
    free(e);
    table_free(&t);
}

static void occurrences(FILE *out, Table t, const char *motif) {
    int k = (int)strlen(motif);
    uint64_t key = 0;
    for (int j = 0; j < k; j++) key = key * 4 + (uint64_t)code[(unsigned char)motif[j]];
    fprintf(out, "%u\t%s\n", table_get(&t, key), motif);
    table_free(&t);
}

/* The 7 tasks in output order, with their length k; taken from the largest k down. */
static const char *motifs[] = {"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"};
static const int task_k[7] = {1, 2, 3, 4, 6, 12, 18};
static const unsigned char *g_seq;
static size_t g_len;
static int nt;
static Table *blocks;   /* blocks[task * nt + b] */
static char *text[7];
static size_t text_len[7];
static atomic_int next_block, next_task;

static void *count_blocks(void *arg) {
    (void)arg;
    for (int n; (n = atomic_fetch_add(&next_block, 1)) < 7 * nt;) {
        int task = 6 - n / nt, b = n % nt, k = task_k[task];
        size_t positions = g_len >= (size_t)k ? g_len - k + 1 : 0;
        Table *t = &blocks[task * nt + b];
        table_init(t, 10);
        count(g_seq, k, positions * b / nt, positions * (b + 1) / nt, t);
    }
    return NULL;
}

static void *merge_and_print(void *arg) {
    (void)arg;
    for (int n; (n = atomic_fetch_add(&next_task, 1)) < 7;) {
        int task = 6 - n;
        Table t = blocks[task * nt];
        for (int b = 1; b < nt; b++) {
            Table *o = &blocks[task * nt + b];
            for (size_t j = 0; j < (size_t)1 << o->bits; j++)
                if (o->counts[j] != 0) table_add(&t, o->keys[j], o->counts[j]);
            table_free(o);
        }
        FILE *out = open_memstream(&text[task], &text_len[task]);
        if (task < 2) frequencies(out, t, g_len, task_k[task]);
        else occurrences(out, t, motifs[task - 2]);
        fclose(out);
    }
    return NULL;
}

static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    return t > 0 ? t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

static void run_threads(void *(*fn)(void *), int n) {
    pthread_t th[n];
    for (int i = 0; i < n; i++) pthread_create(&th[i], NULL, fn, NULL);
    for (int i = 0; i < n; i++) pthread_join(th[i], NULL);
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
    g_seq = seq, g_len = len, nt = threads();
    blocks = malloc(7 * nt * sizeof(Table));
    run_threads(count_blocks, nt);
    run_threads(merge_and_print, nt < 7 ? nt : 7);
    for (int i = 0; i < 7; i++) fwrite(text[i], 1, text_len[i], stdout);
    return 0;
}
