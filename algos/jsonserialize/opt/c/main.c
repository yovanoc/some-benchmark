/* jsonserialize, table opt (SPEC.md §5.4 and annex A.6), C, no library. The single's algorithm,
 * one round after the other: 10 times, builds the document of n records (generator from state 42)
 * as a tree of nodes malloc'ed one by one (objects: array of (key, node) pairs in insertion order,
 * arrays: array of nodes, every list born empty and realloc-doubled), writes it with the
 * hand-written recursive serializer into a byte buffer born empty and realloc-doubled (strings
 * escaped by hand, numbers through snprintf: %lld, and %.17g for the floats), then frees the tree.
 * Prints the bytes of the 10 texts and the CRC-32 (IEEE, hand-written on a 256-entry table) of the
 * last one.
 * One feature of §5.4, family 1, inside each round, with BENCH_CPU pthreads and contiguous blocks
 * of records: the generator runs on the main thread, in order, and keeps its draws (as fasta's
 * multi does); each thread builds one block of records from them, appended in order to the
 * records array. The serializer splits an array of at least PAR_MIN elements into blocks, each
 * written by its own thread into its own buffer, appended in order to the text. The records are
 * freed by the threads in the blocks they were built in. */
#include <inttypes.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* The smallest array whose elements are written and freed by several threads. */
#define PAR_MIN 256

enum Kind { BOOL, INT, FLOAT, STRING, ARRAY, OBJECT };

typedef struct Node Node;
typedef struct { const char *key; Node *value; } Pair;
typedef struct { Node **p; size_t len, cap; } Nodes;
typedef struct { Pair *p; size_t len, cap; } Pairs;

/* A node, malloc'ed one by one. */
struct Node {
    enum Kind kind;
    union {
        int b;
        int64_t i;
        double f;
        char *s;       /* its own copy */
        Nodes items;   /* ARRAY */
        Pairs members; /* OBJECT: insertion order, no hash table */
    };
};

static Node *node(enum Kind kind) {
    Node *n = calloc(1, sizeof *n);
    n->kind = kind;
    return n;
}
static Node *boolean(int b) { Node *n = node(BOOL); n->b = b; return n; }
static Node *integer(int64_t i) { Node *n = node(INT); n->i = i; return n; }
static Node *real(double f) { Node *n = node(FLOAT); n->f = f; return n; }
static Node *string(char *s) { Node *n = node(STRING); n->s = s; return n; }

/* prefix followed by the decimal digits of v, in a string of its own. */
static Node *text(const char *prefix, uint64_t v) {
    char b[32];
    snprintf(b, sizeof b, "%s%" PRIu64, prefix, v);
    return string(strdup(b));
}

static void push(Nodes *l, Node *v) {
    if (l->len == l->cap) {
        l->cap = l->cap ? 2 * l->cap : 4;
        l->p = realloc(l->p, l->cap * sizeof *l->p);
    }
    l->p[l->len++] = v;
}

static void put(Node *o, const char *key, Node *v) {
    Pairs *l = &o->members;
    if (l->len == l->cap) {
        l->cap = l->cap ? 2 * l->cap : 4;
        l->p = realloc(l->p, l->cap * sizeof *l->p);
    }
    l->p[l->len++] = (Pair){key, v};
}

/* Runs f on t threads, the j-th with the j-th of the tasks (each size bytes), and waits for them. */
static void parallel(int t, void *(*f)(void *), void *tasks, size_t size) {
    pthread_t *threads = malloc(t * sizeof *threads);
    for (int j = 0; j < t; j++) pthread_create(&threads[j], NULL, f, (char *)tasks + j * size);
    for (int j = 0; j < t; j++) pthread_join(threads[j], NULL);
    free(threads);
}

/* Block j of the t contiguous blocks of 0..len: [lo(j), lo(j + 1)). */
static size_t lo(int j, int t, size_t len) { return (size_t)j * len / t; }

static void release(Node *n, int t);

typedef struct { Node **items; size_t lo, hi; } FreeTask;

static void *free_block(void *arg) {
    FreeTask *f = arg;
    for (size_t k = f->lo; k < f->hi; k++) release(f->items[k], 1);
    return NULL;
}

/* Frees the tree; with t > 1, the elements of a large array are freed by t threads, in the
 * contiguous blocks of build, so that each thread frees what one thread allocated. */
static void release(Node *n, int t) {
    switch (n->kind) {
    case STRING: free(n->s); break;
    case ARRAY:
        if (t > 1 && n->items.len >= PAR_MIN) {
            FreeTask *tasks = malloc(t * sizeof *tasks);
            for (int j = 0; j < t; j++)
                tasks[j] = (FreeTask){n->items.p, lo(j, t, n->items.len), lo(j + 1, t, n->items.len)};
            parallel(t, free_block, tasks, sizeof *tasks);
            free(tasks);
        } else {
            for (size_t k = 0; k < n->items.len; k++) release(n->items.p[k], t);
        }
        free(n->items.p);
        break;
    case OBJECT:
        for (size_t k = 0; k < n->members.len; k++) release(n->members.p[k].value, t);
        free(n->members.p);
        break;
    default: break;
    }
    free(n);
}

/* state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33. */
static uint64_t next(uint64_t *state) {
    *state = *state * 6364136223846793005u + 1442695040888963407u;
    return *state >> 33;
}

typedef struct { uint32_t *p; size_t len, cap; } Draws;

static void keep(Draws *l, uint64_t r) {
    if (l->len == l->cap) {
        l->cap = l->cap ? 2 * l->cap : 64;
        l->p = realloc(l->p, l->cap * sizeof *l->p);
    }
    l->p[l->len++] = (uint32_t)r;
}

/* The draws of one record, in writing order: active, big, name and the 4 scores, the count of
 * tags, then the tags. r < 2^31 fits in a uint32_t. */
static void draws(Draws *out, uint64_t *state) {
    for (int k = 0; k < 7; k++) keep(out, next(state));
    uint64_t count = next(state);
    keep(out, count);
    for (uint64_t k = 0; k < count % 4; k++) keep(out, next(state));
}

/* The next draw of a block, taken in order. */
static uint64_t take(const uint32_t **d) { return *(*d)++; }

/* Record i, members in alphabetical order, as in the single, from the draws of its block. */
static Node *record(uint64_t i, const uint32_t **d) {
    Node *r = node(OBJECT);
    put(r, "active", boolean(take(d) % 2 == 0));
    put(r, "big", integer((int64_t)(take(d) % 1000000007) * 1000));
    put(r, "id", integer((int64_t)i));
    put(r, "name", text("user-", take(d) % 1000000));
    Node *depth = node(OBJECT);
    put(depth, "value", integer((int64_t)(i % 1000)));
    Node *nested = node(OBJECT);
    put(nested, "depth", depth);
    put(r, "nested", nested);
    put(r, "note", i % 16 == 0 ? string(strdup("line\n\"quoted\"\\end")) : text("note ", i));
    Node *scores = node(ARRAY);
    for (int k = 0; k < 4; k++) push(&scores->items, real((double)(2 * (take(d) % 200000) + 1) / 4.0));
    put(r, "scores", scores);
    uint64_t count = take(d) % 4;
    Node *tags = node(ARRAY);
    for (uint64_t k = 0; k < count; k++) push(&tags->items, text("t", take(d) % 50));
    put(r, "tags", tags);
    return r;
}

typedef struct { const uint32_t *d; uint64_t lo, hi; Nodes part; } BuildTask;

static void *build_block(void *arg) {
    BuildTask *b = arg;
    for (uint64_t i = b->lo; i < b->hi; i++) push(&b->part, record(i, &b->d));
    return NULL;
}

static Node *build(uint64_t n, int t) {
    uint64_t state = 42;
    Draws d = {0};
    size_t *starts = malloc((t + 1) * sizeof *starts); /* the first draw of each block, then the end */
    for (int j = 0; j < t; j++) {
        starts[j] = d.len;
        for (uint64_t i = lo(j, t, n); i < lo(j + 1, t, n); i++) draws(&d, &state);
    }
    starts[t] = d.len;
    BuildTask *tasks = malloc(t * sizeof *tasks);
    for (int j = 0; j < t; j++) tasks[j] = (BuildTask){d.p + starts[j], lo(j, t, n), lo(j + 1, t, n), {0}};
    parallel(t, build_block, tasks, sizeof *tasks);
    Node *records = node(ARRAY);
    for (int j = 0; j < t; j++) {
        for (size_t k = 0; k < tasks[j].part.len; k++) push(&records->items, tasks[j].part.p[k]);
        free(tasks[j].part.p);
    }
    free(tasks);
    free(starts);
    free(d.p);
    Node *root = node(OBJECT);
    put(root, "count", integer((int64_t)n));
    put(root, "records", records);
    return root;
}

typedef struct { char *p; size_t len, cap; } Buffer;

static void append(Buffer *b, const char *s, size_t len) {
    if (b->len + len > b->cap) {
        do b->cap = b->cap ? 2 * b->cap : 64; while (b->len + len > b->cap);
        b->p = realloc(b->p, b->cap);
    }
    memcpy(b->p + b->len, s, len);
    b->len += len;
}
static void byte(Buffer *b, char c) { append(b, &c, 1); }

/* \" \\ \n \r \t, \u00xx for the other bytes under 0x20, the rest as is. */
static void escape(Buffer *b, const char *s) {
    static const char hex[] = "0123456789abcdef";
    byte(b, '"');
    for (; *s; s++) {
        unsigned char c = (unsigned char)*s;
        if (c == '"') append(b, "\\\"", 2);
        else if (c == '\\') append(b, "\\\\", 2);
        else if (c == '\n') append(b, "\\n", 2);
        else if (c == '\r') append(b, "\\r", 2);
        else if (c == '\t') append(b, "\\t", 2);
        else if (c < 0x20) append(b, (char[]){'\\', 'u', '0', '0', hex[c >> 4], hex[c & 15]}, 6);
        else byte(b, (char)c);
    }
    byte(b, '"');
}

static void serialize(Buffer *b, const Node *n, int t);

typedef struct { Node **items; size_t lo, hi; Buffer out; } WriteTask;

static void *write_block(void *arg) {
    WriteTask *w = arg;
    for (size_t k = w->lo; k < w->hi; k++) {
        if (k > 0) byte(&w->out, ',');
        serialize(&w->out, w->items[k], 1);
    }
    return NULL;
}

/* The serializer of the single; with t > 1, the elements of a large array are split into t
 * contiguous blocks, each written by its own thread into its own buffer, appended in order. */
static void serialize(Buffer *b, const Node *n, int t) {
    char num[32];
    switch (n->kind) {
    case BOOL: n->b ? append(b, "true", 4) : append(b, "false", 5); break;
    case INT: append(b, num, snprintf(num, sizeof num, "%" PRId64, n->i)); break;
    /* %.17g: the shortest text of these fractions (odd multiples of 0.25 under 100000), no exponent. */
    case FLOAT: append(b, num, snprintf(num, sizeof num, "%.17g", n->f)); break;
    case STRING: escape(b, n->s); break;
    case ARRAY:
        byte(b, '[');
        if (t > 1 && n->items.len >= PAR_MIN) {
            WriteTask *tasks = malloc(t * sizeof *tasks);
            for (int j = 0; j < t; j++)
                tasks[j] = (WriteTask){n->items.p, lo(j, t, n->items.len), lo(j + 1, t, n->items.len), {0}};
            parallel(t, write_block, tasks, sizeof *tasks);
            for (int j = 0; j < t; j++) {
                if (tasks[j].out.len > 0) append(b, tasks[j].out.p, tasks[j].out.len);
                free(tasks[j].out.p);
            }
            free(tasks);
        } else {
            for (size_t k = 0; k < n->items.len; k++) {
                if (k > 0) byte(b, ',');
                serialize(b, n->items.p[k], t);
            }
        }
        byte(b, ']');
        break;
    case OBJECT:
        byte(b, '{');
        for (size_t k = 0; k < n->members.len; k++) {
            if (k > 0) byte(b, ',');
            escape(b, n->members.p[k].key);
            byte(b, ':');
            serialize(b, n->members.p[k].value, t);
        }
        byte(b, '}');
        break;
    }
}

/* CRC-32 (IEEE): the table of the reflected polynomial 0xEDB88320, then one step per byte. */
static uint32_t crc32(const char *text, size_t len) {
    uint32_t table[256];
    for (uint32_t k = 0; k < 256; k++) {
        uint32_t c = k;
        for (int j = 0; j < 8; j++) c = c & 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
        table[k] = c;
    }
    uint32_t crc = 0xFFFFFFFFu;
    for (size_t i = 0; i < len; i++) crc = table[(crc ^ (unsigned char)text[i]) & 0xFF] ^ (crc >> 8);
    return crc ^ 0xFFFFFFFFu;
}

/* BENCH_CPU when it holds a positive number, else the processors available. */
static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    return t > 0 ? t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

int main(int argc, char **argv) {
    uint64_t n = argc > 1 ? strtoull(argv[1], NULL, 10) : 1000;
    int t = threads();
    size_t bytes = 0;
    Buffer last = {0};
    for (int round = 0; round < 10; round++) {
        Node *tree = build(n, t);
        Buffer text = {0};
        serialize(&text, tree, t);
        bytes += text.len;
        free(last.p);
        last = text;
        release(tree, t);
    }
    printf("bytes=%zu crc32=%" PRIu32 "\n", bytes, crc32(last.p, last.len));
    free(last.p);
    return 0;
}
