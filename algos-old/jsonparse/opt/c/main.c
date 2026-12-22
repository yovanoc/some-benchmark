/* jsonparse, optimized table (see SPEC.md, section 5.4): the single-thread algorithm (single/README.md), with
 * the 10 parse-and-walk rounds taken one by one from a C11 atomic counter by BENCH_CPU POSIX threads
 * (at most 10); each round parses its own tree (malloc per node), walks it and frees it; the totals
 * of round 9 are printed. Not measured against the single: on macOS, strtod serializes the threads
 * on a lock of its libc (about 0.9 s with 10 threads against 1.0 s for c-single, by `time`). */
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* ---- Writing the document ---- */

typedef struct { char *p; size_t len, cap; } Buf;

static void put(Buf *b, const char *s, size_t n) {
    if (b->len + n > b->cap) {
        while (b->len + n > b->cap) b->cap = b->cap ? 2 * b->cap : 1 << 16;
        b->p = realloc(b->p, b->cap);
    }
    memcpy(b->p + b->len, s, n);
    b->len += n;
}
static void puts_(Buf *b, const char *s) { put(b, s, strlen(s)); }
static void putInt(Buf *b, int64_t v) { char t[24]; put(b, t, (size_t)snprintf(t, sizeof t, "%lld", (long long)v)); }
/* %.17g: the scores are exact quarters, printed without trailing zeros (the shortest form). */
static void putReal(Buf *b, double v) { char t[32]; put(b, t, (size_t)snprintf(t, sizeof t, "%.17g", v)); }

/* A JSON string: quotes, \" \\ and control characters escaped. */
static void putStr(Buf *b, const char *s) {
    put(b, "\"", 1);
    for (; *s; s++) {
        unsigned char c = (unsigned char)*s;
        if (c == '"') puts_(b, "\\\"");
        else if (c == '\\') puts_(b, "\\\\");
        else if (c == '\n') puts_(b, "\\n");
        else if (c == '\r') puts_(b, "\\r");
        else if (c == '\t') puts_(b, "\\t");
        else if (c < 0x20) { char t[8]; put(b, t, (size_t)snprintf(t, sizeof t, "\\u%04x", c)); }
        else put(b, (const char *)&c, 1);
    }
    put(b, "\"", 1);
}

static uint64_t state;

static uint64_t next(void) {
    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
    return state >> 33;
}

static void record(Buf *b, uint64_t i) {
    char t[48];
    puts_(b, "{\"active\":");
    puts_(b, next() % 2 == 0 ? "true" : "false");
    puts_(b, ",\"big\":");
    putInt(b, (int64_t)(next() % 1000000007) * 1000);
    puts_(b, ",\"id\":");
    putInt(b, (int64_t)i);
    puts_(b, ",\"name\":");
    snprintf(t, sizeof t, "user-%llu", (unsigned long long)(next() % 1000000));
    putStr(b, t);
    puts_(b, ",\"nested\":{\"depth\":{\"value\":");
    putInt(b, (int64_t)(i % 1000));
    puts_(b, "}},\"note\":");
    if (i % 16 == 0) {
        putStr(b, "line\n\"quoted\"\\end");
    } else {
        snprintf(t, sizeof t, "note %llu", (unsigned long long)i);
        putStr(b, t);
    }
    puts_(b, ",\"scores\":[");
    for (int k = 0; k < 4; k++) {
        if (k) put(b, ",", 1);
        putReal(b, (double)(2 * (next() % 200000) + 1) / 4.0);
    }
    puts_(b, "],\"tags\":[");
    uint64_t count = next() % 4;
    for (uint64_t k = 0; k < count; k++) {
        if (k) put(b, ",", 1);
        snprintf(t, sizeof t, "t%llu", (unsigned long long)(next() % 50));
        putStr(b, t);
    }
    puts_(b, "]}");
}

static Buf build(uint64_t n) {
    Buf b = {0};
    state = 42;
    puts_(&b, "{\"count\":");
    putInt(&b, (int64_t)n);
    puts_(&b, ",\"records\":[");
    for (uint64_t i = 0; i < n; i++) {
        if (i) put(&b, ",", 1);
        record(&b, i);
    }
    puts_(&b, "]}");
    put(&b, "", 1); /* NUL terminator for strtod, not counted */
    b.len--;
    return b;
}

/* ---- The tree and its parser ---- */

typedef enum { OBJECT, ARRAY, STRING, INTEGER, REAL, TRUE, FALSE, NUL } Kind;

typedef struct Node Node;
typedef struct { char *key; size_t keyLen; Node *value; } Member;

struct Node {
    Kind kind;
    union {
        struct { Member *items; size_t len, cap; } object; /* members in text order */
        struct { Node **items; size_t len, cap; } array;
        struct { char *bytes; size_t len; } string;        /* decoded UTF-8 */
        int64_t integer;
        double real;
    };
};

/* The parse position is a parameter of every parse function (a _Thread_local costs a call per
 * access on macOS): p names it inside them. */
#define p (*at)

static _Noreturn void fail(const char **at) {
    fprintf(stderr, "invalid JSON at byte %c\n", *p);
    exit(1);
}

static void ws(const char **at) { while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r') p++; }

static unsigned hex4(const char **at) {
    unsigned v = 0;
    for (int k = 0; k < 4; k++, p++) {
        char c = *p;
        v <<= 4;
        if (c >= '0' && c <= '9') v |= (unsigned)(c - '0');
        else if (c >= 'a' && c <= 'f') v |= (unsigned)(c - 'a' + 10);
        else if (c >= 'A' && c <= 'F') v |= (unsigned)(c - 'A' + 10);
        else fail(at);
    }
    return v;
}

/* Decodes the string at p (after its opening quote) into a new buffer; p ends after the closing quote. */
static char *string(const char **at, size_t *len) {
    const char *end = p;
    while (*end != '"') {
        if (*end == '\0') fail(at);
        end += *end == '\\' ? 2 : 1;
    }
    char *out = malloc((size_t)(end - p) + 1), *o = out; /* decoded never longer than raw */
    while (*p != '"') {
        if (*p != '\\') { *o++ = *p++; continue; }
        p++;
        switch (*p++) {
        case '"': *o++ = '"'; break;
        case '\\': *o++ = '\\'; break;
        case '/': *o++ = '/'; break;
        case 'b': *o++ = '\b'; break;
        case 'f': *o++ = '\f'; break;
        case 'n': *o++ = '\n'; break;
        case 'r': *o++ = '\r'; break;
        case 't': *o++ = '\t'; break;
        case 'u': {
            unsigned c = hex4(at);
            if (c >= 0xD800 && c < 0xDC00 && p[0] == '\\' && p[1] == 'u') {
                const char *save = p;
                p += 2;
                unsigned lo = hex4(at);
                if (lo >= 0xDC00 && lo < 0xE000) c = 0x10000 + ((c - 0xD800) << 10) + (lo - 0xDC00);
                else p = save;
            }
            if (c < 0x80) *o++ = (char)c;
            else if (c < 0x800) { *o++ = (char)(0xC0 | c >> 6); *o++ = (char)(0x80 | (c & 0x3F)); }
            else if (c < 0x10000) {
                *o++ = (char)(0xE0 | c >> 12); *o++ = (char)(0x80 | (c >> 6 & 0x3F)); *o++ = (char)(0x80 | (c & 0x3F));
            } else {
                *o++ = (char)(0xF0 | c >> 18); *o++ = (char)(0x80 | (c >> 12 & 0x3F));
                *o++ = (char)(0x80 | (c >> 6 & 0x3F)); *o++ = (char)(0x80 | (c & 0x3F));
            }
            break;
        }
        default: fail(at);
        }
    }
    p++;
    *len = (size_t)(o - out);
    return out;
}

static Node *node(Kind k) {
    Node *n = malloc(sizeof *n);
    n->kind = k;
    return n;
}

static void literal(const char **at, const char *word) {
    size_t l = strlen(word);
    if (strncmp(p, word, l) != 0) fail(at);
    p += l;
}

static Node *value(const char **at) {
    ws(at);
    switch (*p) {
    case '{': {
        Node *n = node(OBJECT);
        n->object.items = NULL;
        n->object.len = n->object.cap = 0;
        p++;
        ws(at);
        if (*p == '}') { p++; return n; }
        for (;;) {
            ws(at);
            if (*p != '"') fail(at);
            p++;
            Member m;
            m.key = string(at, &m.keyLen);
            ws(at);
            if (*p++ != ':') fail(at);
            m.value = value(at);
            if (n->object.len == n->object.cap) {
                n->object.cap = n->object.cap ? 2 * n->object.cap : 4;
                n->object.items = realloc(n->object.items, n->object.cap * sizeof(Member));
            }
            n->object.items[n->object.len++] = m;
            ws(at);
            if (*p == ',') { p++; continue; }
            if (*p++ != '}') fail(at);
            return n;
        }
    }
    case '[': {
        Node *n = node(ARRAY);
        n->array.items = NULL;
        n->array.len = n->array.cap = 0;
        p++;
        ws(at);
        if (*p == ']') { p++; return n; }
        for (;;) {
            Node *e = value(at);
            if (n->array.len == n->array.cap) {
                n->array.cap = n->array.cap ? 2 * n->array.cap : 4;
                n->array.items = realloc(n->array.items, n->array.cap * sizeof(Node *));
            }
            n->array.items[n->array.len++] = e;
            ws(at);
            if (*p == ',') { p++; continue; }
            if (*p++ != ']') fail(at);
            return n;
        }
    }
    case '"': {
        Node *n = node(STRING);
        p++;
        n->string.bytes = string(at, &n->string.len);
        return n;
    }
    case 't': literal(at, "true"); return node(TRUE);
    case 'f': literal(at, "false"); return node(FALSE);
    case 'n': literal(at, "null"); return node(NUL);
    default: {
        const char *start = p;
        int neg = *p == '-';
        if (neg) p++;
        if (*p < '0' || *p > '9') fail(at);
        uint64_t v = 0; /* shortcut: no overflow check, the document stays far below 2^63 */
        while (*p >= '0' && *p <= '9') v = v * 10 + (uint64_t)(*p++ - '0');
        if (*p == '.' || *p == 'e' || *p == 'E') {
            Node *n = node(REAL);
            char *end;
            n->real = strtod(start, &end);
            p = end;
            return n;
        }
        Node *n = node(INTEGER);
        n->integer = (int64_t)(neg ? 0 - v : v);
        return n;
    }
    }
}

static Node *parse(const char *text) {
    const char **at = &text;
    Node *root = value(at);
    ws(at);
    if (*p != '\0') fail(at);
    return root;
}
#undef p

static void release(Node *n) {
    if (n->kind == OBJECT) {
        for (size_t k = 0; k < n->object.len; k++) { free(n->object.items[k].key); release(n->object.items[k].value); }
        free(n->object.items);
    } else if (n->kind == ARRAY) {
        for (size_t k = 0; k < n->array.len; k++) release(n->array.items[k]);
        free(n->array.items);
    } else if (n->kind == STRING) {
        free(n->string.bytes);
    }
    free(n);
}

/* ---- The walk ---- */

typedef struct {
    uint64_t objects, arrays, strings, stringBytes, trues;
    int64_t integers, quarters;
} Walk;

static void visit(const Node *n, Walk *w) {
    switch (n->kind) {
    case OBJECT:
        w->objects++;
        for (size_t k = 0; k < n->object.len; k++) {
            w->stringBytes += n->object.items[k].keyLen;
            visit(n->object.items[k].value, w);
        }
        break;
    case ARRAY:
        w->arrays++;
        for (size_t k = 0; k < n->array.len; k++) visit(n->array.items[k], w);
        break;
    case STRING:
        w->strings++;
        w->stringBytes += n->string.len;
        break;
    case INTEGER: w->integers = (int64_t)((uint64_t)w->integers + (uint64_t)n->integer); break;
    case REAL: w->quarters += (int64_t)(n->real * 4.0); break;
    case TRUE: w->trues++; break;
    default: break;
    }
}

static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    return t > 0 ? t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

enum { ROUNDS = 10 };
static const char *text;
static Walk walks[ROUNDS];
static atomic_int nextRound;

static void *work(void *arg) {
    (void)arg;
    for (int round; (round = atomic_fetch_add(&nextRound, 1)) < ROUNDS;) {
        Node *tree = parse(text);
        Walk w = {0};
        visit(tree, &w);
        release(tree);
        walks[round] = w;
    }
    return NULL;
}

int main(int argc, char **argv) {
    uint64_t n = argc > 1 ? strtoull(argv[1], NULL, 10) : 1000;
    Buf doc = build(n);
    text = doc.p;
    int nt = threads();
    if (nt > ROUNDS) nt = ROUNDS;
    pthread_t t[ROUNDS];
    for (int k = 0; k < nt; k++) pthread_create(&t[k], NULL, work, NULL);
    for (int k = 0; k < nt; k++) pthread_join(t[k], NULL);
    Walk last = walks[ROUNDS - 1];
    printf("bytes=%llu objects=%llu arrays=%llu strings=%llu stringBytes=%llu trues=%llu integers=%lld quarters=%lld\n",
           (unsigned long long)doc.len, (unsigned long long)last.objects, (unsigned long long)last.arrays,
           (unsigned long long)last.strings, (unsigned long long)last.stringBytes, (unsigned long long)last.trues,
           (long long)last.integers, (long long)last.quarters);
    free(doc.p);
    return 0;
}
