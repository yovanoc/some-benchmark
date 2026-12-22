/* jsonparse, table opt (SPEC.md §5.4 and annex A.5), C, no library. The single's algorithm: the
 * program writes the document of n records itself as compact JSON (members in alphabetical order,
 * every string through an escaping function, numbers through snprintf), then 10 times, one round
 * after the other: parses the text with a hand-written recursive-descent parser (one function per
 * kind of value) into a tree of nodes malloc'ed one by one (objects: arrays of (key, node) pairs in
 * text order, arrays: arrays of nodes, both grown by realloc doubling; strings decoded into their
 * own buffer), walks the tree recursively and frees it node by node. Prints the length of the text
 * and the counters summed over the 10 walks.
 * One feature of §5.4, family 1: the walk of an array of at least PAR_MIN elements (the records)
 * is split into BENCH_CPU contiguous blocks, each walked by its own POSIX thread, and their
 * counters are added. The parser stays sequential, and the tree is freed by the thread that
 * allocated it, as in the single: freeing it from other threads would contend on its allocator. */
#include <inttypes.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static void *ok(void *p) {
    if (!p) {
        fputs("out of memory\n", stderr);
        exit(1);
    }
    return p;
}

/* ---- Writing the document ---- */

typedef struct {
    char *p;
    size_t len, cap;
} Buf;

/* Appends n bytes, keeping room for the NUL that ends the text. */
static void put(Buf *b, const char *s, size_t n) {
    if (b->len + n + 1 > b->cap) {
        while (b->len + n + 1 > b->cap) b->cap = b->cap ? 2 * b->cap : 1 << 16;
        b->p = ok(realloc(b->p, b->cap));
    }
    memcpy(b->p + b->len, s, n);
    b->len += n;
}

static void puts_(Buf *b, const char *s) { put(b, s, strlen(s)); }
static void putc_(Buf *b, char c) { put(b, &c, 1); }

static void putInt(Buf *b, int64_t v) {
    char t[24];
    put(b, t, (size_t)snprintf(t, sizeof t, "%" PRId64, v));
}

/* %.17g of an exact quarter, never an integer (annex A.5), is its shortest form: 12345.75. */
static void putReal(Buf *b, double v) {
    char t[32];
    put(b, t, (size_t)snprintf(t, sizeof t, "%.17g", v));
}

/* A JSON string: \" \\ \n \r \t, \u00xx for the other control characters. */
static void putStr(Buf *b, const char *s) {
    putc_(b, '"');
    for (; *s; s++) {
        unsigned char c = (unsigned char)*s;
        switch (c) {
        case '"': puts_(b, "\\\""); break;
        case '\\': puts_(b, "\\\\"); break;
        case '\n': puts_(b, "\\n"); break;
        case '\r': puts_(b, "\\r"); break;
        case '\t': puts_(b, "\\t"); break;
        default:
            if (c < 0x20) {
                char t[8];
                snprintf(t, sizeof t, "\\u%04x", c);
                puts_(b, t);
            } else {
                putc_(b, (char)c);
            }
        }
    }
    putc_(b, '"');
}

/* The byte before a member ('{' or ','), its name and the colon. */
static void key(Buf *b, char before, const char *name) {
    putc_(b, before);
    putStr(b, name);
    putc_(b, ':');
}

/* state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33. */
static uint64_t state = 42;

static uint64_t next(void) {
    state = state * 6364136223846793005u + 1442695040888963407u;
    return state >> 33;
}

/* Record i, each draw of the generator in writing order (the count of tags before the tags). */
static void record(Buf *b, uint64_t i) {
    char t[32];
    key(b, '{', "active");
    puts_(b, next() % 2 == 0 ? "true" : "false");
    key(b, ',', "big");
    putInt(b, (int64_t)(next() % 1000000007) * 1000);
    key(b, ',', "id");
    putInt(b, (int64_t)i);
    key(b, ',', "name");
    snprintf(t, sizeof t, "user-%" PRIu64, next() % 1000000);
    putStr(b, t);
    key(b, ',', "nested");
    key(b, '{', "depth");
    key(b, '{', "value");
    putInt(b, (int64_t)(i % 1000));
    puts_(b, "}}");
    key(b, ',', "note");
    if (i % 16 == 0) {
        putStr(b, "line\n\"quoted\"\\end");
    } else {
        snprintf(t, sizeof t, "note %" PRIu64, i);
        putStr(b, t);
    }
    key(b, ',', "scores");
    putc_(b, '[');
    for (int k = 0; k < 4; k++) {
        if (k > 0) putc_(b, ',');
        putReal(b, (double)(2 * (next() % 200000) + 1) / 4.0);
    }
    putc_(b, ']');
    key(b, ',', "tags");
    putc_(b, '[');
    uint64_t count = next() % 4;
    for (uint64_t k = 0; k < count; k++) {
        if (k > 0) putc_(b, ',');
        snprintf(t, sizeof t, "t%" PRIu64, next() % 50);
        putStr(b, t);
    }
    puts_(b, "]}");
}

static Buf document(uint64_t n) {
    Buf b = {0};
    key(&b, '{', "count");
    putInt(&b, (int64_t)n);
    key(&b, ',', "records");
    putc_(&b, '[');
    for (uint64_t i = 0; i < n; i++) {
        if (i > 0) putc_(&b, ',');
        record(&b, i);
    }
    puts_(&b, "]}");
    b.p[b.len] = '\0'; /* the parser's end mark, not part of the text */
    return b;
}

/* ---- The tree and its parser ---- */

typedef enum { OBJECT, ARRAY, STRING, INTEGER, REAL, TRUE_, FALSE_, NULL_ } Kind;

typedef struct Node Node;

typedef struct {
    char *bytes; /* decoded UTF-8, in a buffer of the raw length */
    size_t len;
} Str;

typedef struct {
    Str key;
    Node *value;
} Member;

/* A node, malloc'ed one by one: a tagged union. */
struct Node {
    Kind kind;
    union {
        struct {
            Member *items; /* members in text order, no hash table */
            size_t len, cap;
        } object;
        struct {
            Node **items;
            size_t len, cap;
        } array;
        Str string;
        int64_t integer;
        double real;
    };
};

/* The text ends with a NUL at s[len], which no rule accepts: the parser never reads past it. */
typedef struct {
    const unsigned char *s;
    size_t i;
} Parser;

static _Noreturn void fail(const Parser *p) {
    fprintf(stderr, "invalid JSON at byte %zu\n", p->i);
    exit(1);
}

static Node *newNode(Kind kind) {
    Node *n = ok(malloc(sizeof *n));
    n->kind = kind;
    return n;
}

static void ws(Parser *p) {
    for (;;) {
        unsigned char c = p->s[p->i];
        if (c != ' ' && c != '\t' && c != '\n' && c != '\r') return;
        p->i++;
    }
}

static void expect(Parser *p, unsigned char c) {
    if (p->s[p->i] != c) fail(p);
    p->i++;
}

static uint32_t hex4(Parser *p) {
    uint32_t v = 0;
    for (int k = 0; k < 4; k++) {
        unsigned char c = p->s[p->i];
        uint32_t d;
        if (c >= '0' && c <= '9') d = c - '0';
        else if (c >= 'a' && c <= 'f') d = c - 'a' + 10;
        else if (c >= 'A' && c <= 'F') d = c - 'A' + 10;
        else fail(p);
        v = v << 4 | d;
        p->i++;
    }
    return v;
}

/* Writes code point c (not a surrogate) in UTF-8; returns its length. */
static size_t utf8(char *o, uint32_t c) {
    if (c < 0x80) {
        o[0] = (char)c;
        return 1;
    }
    if (c < 0x800) {
        o[0] = (char)(0xC0 | c >> 6);
        o[1] = (char)(0x80 | (c & 0x3F));
        return 2;
    }
    if (c < 0x10000) {
        o[0] = (char)(0xE0 | c >> 12);
        o[1] = (char)(0x80 | (c >> 6 & 0x3F));
        o[2] = (char)(0x80 | (c & 0x3F));
        return 3;
    }
    o[0] = (char)(0xF0 | c >> 18);
    o[1] = (char)(0x80 | (c >> 12 & 0x3F));
    o[2] = (char)(0x80 | (c >> 6 & 0x3F));
    o[3] = (char)(0x80 | (c & 0x3F));
    return 4;
}

/* The string at the current quote, decoded into a buffer of its raw length (the decoded text is
 * never longer); ends after the closing quote. */
static Str string(Parser *p) {
    expect(p, '"');
    const unsigned char *s = p->s;
    size_t end = p->i;
    for (;;) {
        unsigned char c = s[end];
        if (c == '"') break;
        if (c < 0x20) { /* a control character, or the end of the text */
            p->i = end;
            fail(p);
        }
        end += c == '\\' && s[end + 1] != '\0' ? 2 : 1;
    }
    size_t raw = end - p->i;
    Str out = {malloc(raw), 0};
    if (!out.bytes && raw) ok(NULL);
    while (p->i < end) {
        unsigned char c = s[p->i++];
        if (c != '\\') {
            out.bytes[out.len++] = (char)c;
            continue;
        }
        unsigned char e = s[p->i++];
        switch (e) {
        case '"': case '\\': case '/': out.bytes[out.len++] = (char)e; break;
        case 'b': out.bytes[out.len++] = '\b'; break;
        case 'f': out.bytes[out.len++] = '\f'; break;
        case 'n': out.bytes[out.len++] = '\n'; break;
        case 'r': out.bytes[out.len++] = '\r'; break;
        case 't': out.bytes[out.len++] = '\t'; break;
        case 'u': {
            uint32_t c = hex4(p);
            if (c >= 0xD800 && c < 0xDC00 && s[p->i] == '\\' && s[p->i + 1] == 'u') {
                size_t at = p->i;
                p->i += 2;
                uint32_t low = hex4(p);
                if (low >= 0xDC00 && low < 0xE000) c = 0x10000 + ((c - 0xD800) << 10) + (low - 0xDC00);
                else p->i = at; /* not a pair: that escape is read on its own */
            }
            if (c >= 0xD800 && c < 0xE000) fail(p); /* a lone surrogate */
            out.len += utf8(out.bytes + out.len, c);
            break;
        }
        default:
            p->i--;
            fail(p);
        }
    }
    p->i++;
    return out;
}

/* One digit or more. */
static void digits(Parser *p) {
    if (p->s[p->i] < '0' || p->s[p->i] > '9') fail(p);
    while (p->s[p->i] >= '0' && p->s[p->i] <= '9') p->i++;
}

/* -?(0|[1-9][0-9]*)(.[0-9]+)?([eE][+-]?[0-9]+)? : without '.', 'e' or 'E', an int64 accumulated
 * digit by digit; else a real, converted by strtod. */
static Node *number(Parser *p) {
    const unsigned char *s = p->s;
    size_t start = p->i;
    int negative = s[p->i] == '-';
    if (negative) p->i++;
    int64_t v = 0; /* built negative, so that INT64_MIN fits */
    int overflow = 0;
    if (s[p->i] == '0') {
        p->i++;
    } else if (s[p->i] >= '1' && s[p->i] <= '9') {
        for (; s[p->i] >= '0' && s[p->i] <= '9'; p->i++) {
            int d = s[p->i] - '0';
            /* INT64_MIN = 10 * (INT64_MIN / 10) + INT64_MIN % 10, the remainder being -8 */
            if (v < INT64_MIN / 10 || (v == INT64_MIN / 10 && d > -(INT64_MIN % 10)))
                overflow = 1; /* an error only if the number is an integer */
            else
                v = v * 10 - d;
        }
    } else {
        fail(p);
    }
    int real = 0;
    if (s[p->i] == '.') {
        real = 1;
        p->i++;
        digits(p);
    }
    if (s[p->i] == 'e' || s[p->i] == 'E') {
        real = 1;
        p->i++;
        if (s[p->i] == '+' || s[p->i] == '-') p->i++;
        digits(p);
    }
    if (real) {
        Node *n = newNode(REAL);
        n->real = strtod((const char *)s + start, NULL); /* stops where the number ends */
        return n;
    }
    if (overflow || (!negative && v == INT64_MIN)) fail(p); /* beyond int64 */
    Node *n = newNode(INTEGER);
    n->integer = negative ? v : -v;
    return n;
}

static Node *literal(Parser *p, const char *word, Kind kind) {
    for (size_t k = 0; word[k]; k++)
        if (p->s[p->i + k] != (unsigned char)word[k]) fail(p); /* stops at the end mark */
    p->i += strlen(word);
    return newNode(kind);
}

static Node *value(Parser *p);

static Node *object(Parser *p) {
    expect(p, '{');
    Member *items = NULL;
    size_t len = 0, cap = 0;
    ws(p);
    if (p->s[p->i] == '}') {
        p->i++;
    } else {
        for (;;) {
            ws(p);
            Str key = string(p);
            ws(p);
            expect(p, ':');
            Node *v = value(p);
            if (len == cap) {
                cap = cap ? 2 * cap : 4;
                items = ok(realloc(items, cap * sizeof *items));
            }
            items[len++] = (Member){key, v};
            ws(p);
            if (p->s[p->i] == ',') {
                p->i++;
                continue;
            }
            expect(p, '}');
            break;
        }
    }
    Node *n = newNode(OBJECT);
    n->object.items = items;
    n->object.len = len;
    n->object.cap = cap;
    return n;
}

static Node *array(Parser *p) {
    expect(p, '[');
    Node **items = NULL;
    size_t len = 0, cap = 0;
    ws(p);
    if (p->s[p->i] == ']') {
        p->i++;
    } else {
        for (;;) {
            Node *v = value(p);
            if (len == cap) {
                cap = cap ? 2 * cap : 4;
                items = ok(realloc(items, cap * sizeof *items));
            }
            items[len++] = v;
            ws(p);
            if (p->s[p->i] == ',') {
                p->i++;
                continue;
            }
            expect(p, ']');
            break;
        }
    }
    Node *n = newNode(ARRAY);
    n->array.items = items;
    n->array.len = len;
    n->array.cap = cap;
    return n;
}

static Node *value(Parser *p) {
    ws(p);
    switch (p->s[p->i]) {
    case '{': return object(p);
    case '[': return array(p);
    case '"': {
        Str s = string(p);
        Node *n = newNode(STRING);
        n->string = s;
        return n;
    }
    case 't': return literal(p, "true", TRUE_);
    case 'f': return literal(p, "false", FALSE_);
    case 'n': return literal(p, "null", NULL_);
    case '-': case '0': case '1': case '2': case '3': case '4':
    case '5': case '6': case '7': case '8': case '9': return number(p);
    default: fail(p);
    }
}

/* text[len] is the NUL end mark. */
static Node *parse(const char *text, size_t len) {
    Parser p = {(const unsigned char *)text, 0};
    Node *root = value(&p);
    ws(&p);
    if (p.i != len) fail(&p);
    return root;
}

static void release(Node *n) {
    switch (n->kind) {
    case OBJECT:
        for (size_t k = 0; k < n->object.len; k++) {
            free(n->object.items[k].key.bytes);
            release(n->object.items[k].value);
        }
        free(n->object.items);
        break;
    case ARRAY:
        for (size_t k = 0; k < n->array.len; k++) release(n->array.items[k]);
        free(n->array.items);
        break;
    case STRING: free(n->string.bytes); break;
    default: break;
    }
    free(n);
}

/* ---- The walk ---- */

typedef struct {
    uint64_t objects, arrays, strings, stringBytes, trues;
    int64_t integers, quarters;
} Counters;

/* The smallest array whose elements are walked by several threads. */
enum { PAR_MIN = 256 };

static void visit(Counters *c, const Node *n, int t);

/* A block of contiguous elements, walked by its own thread. */
typedef struct {
    Node **items;
    size_t len;
    Counters c;
    pthread_t thread;
} Block;

static void *walkBlock(void *arg) {
    Block *b = arg;
    Counters c = {0}; /* on this thread's stack: no false sharing with the other blocks */
    for (size_t k = 0; k < b->len; k++) visit(&c, b->items[k], 1);
    b->c = c;
    return NULL;
}

static void add(Counters *c, const Counters *d) {
    c->objects += d->objects;
    c->arrays += d->arrays;
    c->strings += d->strings;
    c->stringBytes += d->stringBytes;
    c->trues += d->trues;
    c->integers += d->integers;
    c->quarters += d->quarters;
}

/* The walk of the single; with t > 1, the elements of a large array are split into t contiguous
 * blocks, each walked by its own thread (sums: the same in any order). */
static void visit(Counters *c, const Node *n, int t) {
    switch (n->kind) {
    case OBJECT:
        c->objects++;
        for (size_t k = 0; k < n->object.len; k++) {
            c->stringBytes += n->object.items[k].key.len;
            visit(c, n->object.items[k].value, t);
        }
        break;
    case ARRAY:
        c->arrays++;
        if (t > 1 && n->array.len >= PAR_MIN) {
            size_t size = (n->array.len + (size_t)t - 1) / (size_t)t;
            size_t count = (n->array.len + size - 1) / size;
            Block *blocks = ok(calloc(count, sizeof *blocks));
            for (size_t k = 0; k < count; k++) {
                blocks[k].items = n->array.items + k * size;
                blocks[k].len = k + 1 < count ? size : n->array.len - k * size;
                if (pthread_create(&blocks[k].thread, NULL, walkBlock, &blocks[k]) != 0) {
                    fputs("cannot create a thread\n", stderr);
                    exit(1);
                }
            }
            for (size_t k = 0; k < count; k++) {
                pthread_join(blocks[k].thread, NULL);
                add(c, &blocks[k].c);
            }
            free(blocks);
        } else {
            for (size_t k = 0; k < n->array.len; k++) visit(c, n->array.items[k], t);
        }
        break;
    case STRING:
        c->strings++;
        c->stringBytes += n->string.len;
        break;
    case INTEGER: c->integers += n->integer; break;
    case REAL: c->quarters += (int64_t)(n->real * 4.0); break; /* the conversion truncates toward zero */
    case TRUE_: c->trues++; break;
    case FALSE_: case NULL_: break;
    }
}

/* BENCH_CPU when it holds a positive number, else the processors online. */
static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    long t = e ? strtol(e, NULL, 10) : 0;
    if (t > 0) return (int)t;
    long cpus = sysconf(_SC_NPROCESSORS_ONLN);
    return cpus > 0 ? (int)cpus : 1;
}

int main(int argc, char **argv) {
    uint64_t n = argc > 1 ? strtoull(argv[1], NULL, 10) : 1000;
    int t = threads();
    Buf text = document(n);
    Counters c = {0};
    for (int round = 0; round < 10; round++) {
        Node *tree = parse(text.p, text.len);
        visit(&c, tree, t);
        release(tree);
    }
    printf("bytes=%zu objects=%" PRIu64 " arrays=%" PRIu64 " strings=%" PRIu64 " stringBytes=%" PRIu64
           " trues=%" PRIu64 " integers=%" PRId64 " quarters=%" PRId64 "\n",
           10 * text.len, /* the bytes of the 10 analyses */
           c.objects, c.arrays, c.strings, c.stringBytes, c.trues, c.integers, c.quarters);
    free(text.p);
    return 0;
}
