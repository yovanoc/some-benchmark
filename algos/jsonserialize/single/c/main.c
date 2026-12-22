/* jsonserialize, table single (SPEC.md, annex A.6), C, no library. 10 times: builds the document
 * of n records (generator from state 42) as a tree of nodes malloc'ed one by one (objects: array
 * of (key, node) pairs in insertion order, arrays: array of nodes, every list born empty and
 * realloc-doubled), writes it with a hand-written recursive serializer into a byte buffer born
 * empty and realloc-doubled (strings escaped by hand, numbers through snprintf: %lld, and %.17g for
 * the floats, which gives their shortest text here), then frees the tree. Prints the bytes of the
 * 10 texts and the CRC-32 (IEEE, hand-written on a 256-entry table) of the last one. */
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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

static void release(Node *n) {
    switch (n->kind) {
    case STRING: free(n->s); break;
    case ARRAY:
        for (size_t k = 0; k < n->items.len; k++) release(n->items.p[k]);
        free(n->items.p);
        break;
    case OBJECT:
        for (size_t k = 0; k < n->members.len; k++) release(n->members.p[k].value);
        free(n->members.p);
        break;
    default: break;
    }
    free(n);
}

/* state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33. */
static uint64_t state;

static uint64_t next(void) {
    state = state * 6364136223846793005u + 1442695040888963407u;
    return state >> 33;
}

/* Record i, members in alphabetical order, each draw in writing order (the count of tags before
 * the tags). */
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
    put(r, "note", i % 16 == 0 ? string(strdup("line\n\"quoted\"\\end")) : text("note ", i));
    Node *scores = node(ARRAY);
    for (int k = 0; k < 4; k++) push(&scores->items, real((double)(2 * (next() % 200000) + 1) / 4.0));
    put(r, "scores", scores);
    uint64_t count = next() % 4;
    Node *tags = node(ARRAY);
    for (uint64_t k = 0; k < count; k++) push(&tags->items, text("t", next() % 50));
    put(r, "tags", tags);
    return r;
}

static Node *build(uint64_t n) {
    state = 42;
    Node *records = node(ARRAY);
    for (uint64_t i = 0; i < n; i++) push(&records->items, record(i));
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

static void serialize(Buffer *b, const Node *n) {
    char num[32];
    switch (n->kind) {
    case BOOL: n->b ? append(b, "true", 4) : append(b, "false", 5); break;
    case INT: append(b, num, snprintf(num, sizeof num, "%" PRId64, n->i)); break;
    /* %.17g: the shortest text of these fractions (odd multiples of 0.25 under 100000), no exponent. */
    case FLOAT: append(b, num, snprintf(num, sizeof num, "%.17g", n->f)); break;
    case STRING: escape(b, n->s); break;
    case ARRAY:
        byte(b, '[');
        for (size_t k = 0; k < n->items.len; k++) {
            if (k > 0) byte(b, ',');
            serialize(b, n->items.p[k]);
        }
        byte(b, ']');
        break;
    case OBJECT:
        byte(b, '{');
        for (size_t k = 0; k < n->members.len; k++) {
            if (k > 0) byte(b, ',');
            escape(b, n->members.p[k].key);
            byte(b, ':');
            serialize(b, n->members.p[k].value);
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

int main(int argc, char **argv) {
    uint64_t n = argc > 1 ? strtoull(argv[1], NULL, 10) : 1000;
    size_t bytes = 0;
    Buffer last = {0};
    for (int round = 0; round < 10; round++) {
        Node *tree = build(n);
        Buffer text = {0};
        serialize(&text, tree);
        bytes += text.len;
        free(last.p);
        last = text;
        release(tree);
    }
    printf("bytes=%zu crc32=%" PRIu32 "\n", bytes, crc32(last.p, last.len));
    free(last.p);
    return 0;
}
