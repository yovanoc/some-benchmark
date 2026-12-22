/* jsonserialize, optimized table (see SPEC.md, section 5.4): the single-thread algorithm (see single/README.md),
 * with the 10 rounds taken one by one from an atomic counter by BENCH_CPU pthreads (at most 10),
 * each with its own generator (_Thread_local); the text of the last round is kept.
 * C version: a tree of nodes allocated one by one with malloc (objects: growable
 * array of (key, node) pairs; arrays: growable array of nodes), written by a hand-written recursive
 * serializer into a growing byte buffer, then a hand-written CRC-32 on a 256-entry table.
 * 10 times, builds the document of n records and writes it in compact form; prints the size
 * and the CRC-32 (IEEE) of the last text. */
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

enum Kind { BOOL, INT, FLOAT, STRING, ARRAY, OBJECT };

typedef struct Node Node;
typedef struct { const char *key; Node *value; } Pair;

struct Node {
    enum Kind kind;
    union {
        int b;
        int64_t i;
        double f;
        struct { char *s; int owned; };                 /* STRING: owned unless a literal */
        struct { Node **items; size_t len, cap; };      /* ARRAY */
        struct { Pair *members; size_t mlen, mcap; };   /* OBJECT */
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
static Node *literal(const char *s) { Node *n = node(STRING); n->s = (char *)s; return n; }

static void push(Node *a, Node *v) {
    if (a->len == a->cap) {
        a->cap = a->cap ? 2 * a->cap : 4;
        a->items = realloc(a->items, a->cap * sizeof *a->items);
    }
    a->items[a->len++] = v;
}

static void put(Node *o, const char *key, Node *v) {
    if (o->mlen == o->mcap) {
        o->mcap = o->mcap ? 2 * o->mcap : 4;
        o->members = realloc(o->members, o->mcap * sizeof *o->members);
    }
    o->members[o->mlen++] = (Pair){key, v};
}

static void release(Node *n) {
    if (n->kind == STRING && n->owned) free(n->s);
    if (n->kind == ARRAY) {
        for (size_t k = 0; k < n->len; k++) release(n->items[k]);
        free(n->items);
    }
    if (n->kind == OBJECT) {
        for (size_t k = 0; k < n->mlen; k++) release(n->members[k].value);
        free(n->members);
    }
    free(n);
}

static _Thread_local uint64_t state;

static uint64_t next(void) {
    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
    return state >> 33;
}

/* prefix followed by the decimal digits of v, in a string of its own. */
static Node *text(const char *prefix, uint64_t v) {
    char b[48];
    int len = snprintf(b, sizeof b, "%s%llu", prefix, (unsigned long long)v);
    Node *n = node(STRING);
    n->s = memcpy(malloc(len + 1), b, len + 1);
    n->owned = 1;
    return n;
}

static Node *record(uint64_t i) {
    Node *r = node(OBJECT);
    put(r, "active", boolean(next() % 2 == 0));
    put(r, "big", integer((int64_t)(next() % 1000000007) * 1000));
    put(r, "id", integer((int64_t)i));
    put(r, "name", text("user-", next() % 1000000));
    Node *depth = node(OBJECT);
    put(depth, "value", integer((int64_t)(i % 1000)));
    Node *nested = node(OBJECT);
    put(nested, "depth", depth);
    put(r, "nested", nested);
    put(r, "note", i % 16 == 0 ? literal("line\n\"quoted\"\\end") : text("note ", i));
    Node *scores = node(ARRAY);
    for (int k = 0; k < 4; k++) push(scores, real((double)(2 * (next() % 200000) + 1) / 4.0));
    put(r, "scores", scores);
    uint64_t count = next() % 4;
    Node *tags = node(ARRAY);
    for (uint64_t k = 0; k < count; k++) push(tags, text("t", next() % 50));
    put(r, "tags", tags);
    return r;
}

static Node *build(uint64_t n) {
    state = 42;
    Node *root = node(OBJECT);
    put(root, "count", integer((int64_t)n));
    Node *records = node(ARRAY);
    for (uint64_t i = 0; i < n; i++) push(records, record(i));
    put(root, "records", records);
    return root;
}

typedef struct { char *p; size_t len, cap; } Buffer;

static void reserve(Buffer *b, size_t more) {
    if (b->len + more <= b->cap) return;
    while (b->len + more > b->cap) b->cap = b->cap ? 2 * b->cap : 64;
    b->p = realloc(b->p, b->cap);
}
static void byte(Buffer *b, char c) { reserve(b, 1); b->p[b->len++] = c; }
static void bytes(Buffer *b, const char *s, size_t len) { reserve(b, len); memcpy(b->p + b->len, s, len); b->len += len; }

static void string(Buffer *b, const char *s) {
    static const char hex[] = "0123456789abcdef";
    byte(b, '"');
    for (; *s; s++) {
        unsigned char c = (unsigned char)*s;
        if (c == '"') bytes(b, "\\\"", 2);
        else if (c == '\\') bytes(b, "\\\\", 2);
        else if (c == '\n') bytes(b, "\\n", 2);
        else if (c == '\r') bytes(b, "\\r", 2);
        else if (c == '\t') bytes(b, "\\t", 2);
        else if (c < 0x20) { bytes(b, "\\u00", 4); byte(b, hex[c >> 4]); byte(b, hex[c & 15]); }
        else byte(b, (char)c);
    }
    byte(b, '"');
}

static void serialize(Buffer *b, const Node *n) {
    char num[32];
    switch (n->kind) {
    case BOOL: n->b ? bytes(b, "true", 4) : bytes(b, "false", 5); break;
    case INT: bytes(b, num, snprintf(num, sizeof num, "%lld", (long long)n->i)); break;
    /* %.17g: the shortest text of these fractions (multiples of 0.25 under 100000), no exponent. */
    case FLOAT: bytes(b, num, snprintf(num, sizeof num, "%.17g", n->f)); break;
    case STRING: string(b, n->s); break;
    case ARRAY:
        byte(b, '[');
        for (size_t k = 0; k < n->len; k++) {
            if (k) byte(b, ',');
            serialize(b, n->items[k]);
        }
        byte(b, ']');
        break;
    case OBJECT:
        byte(b, '{');
        for (size_t k = 0; k < n->mlen; k++) {
            if (k) byte(b, ',');
            string(b, n->members[k].key);
            byte(b, ':');
            serialize(b, n->members[k].value);
        }
        byte(b, '}');
        break;
    }
}

#define ROUNDS 10

static uint64_t n;
static atomic_int next_round;
static Buffer last;

static void *worker(void *arg) {
    (void)arg;
    for (int round; (round = atomic_fetch_add(&next_round, 1)) < ROUNDS;) {
        Buffer text = {0};
        Node *doc = build(n);
        serialize(&text, doc);
        release(doc);
        if (round == ROUNDS - 1) last = text;
        else free(text.p);
    }
    return NULL;
}

static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    if (t <= 0) t = (int)sysconf(_SC_NPROCESSORS_ONLN);
    return t < ROUNDS ? t : ROUNDS;
}

int main(int argc, char **argv) {
    n = argc > 1 ? strtoull(argv[1], NULL, 10) : 1000;
    int nt = threads();
    pthread_t running[ROUNDS];
    for (int t = 0; t < nt; t++) pthread_create(&running[t], NULL, worker, NULL);
    for (int t = 0; t < nt; t++) pthread_join(running[t], NULL);
    Buffer text = last;
    uint32_t table[256];
    for (uint32_t k = 0; k < 256; k++) {
        uint32_t c = k;
        for (int j = 0; j < 8; j++) c = c & 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
        table[k] = c;
    }
    uint32_t crc = 0xFFFFFFFFu;
    for (size_t i = 0; i < text.len; i++) crc = table[(crc ^ (unsigned char)text.p[i]) & 0xFF] ^ (crc >> 8);
    printf("bytes=%llu crc32=%lu\n", (unsigned long long)text.len, (unsigned long)(crc ^ 0xFFFFFFFFu));
    free(text.p);
    return 0;
}
