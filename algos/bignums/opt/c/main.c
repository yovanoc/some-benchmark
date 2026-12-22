/* bignums, opt (SPEC.md, §5.4 and annex A.1): the single program, plus family 1 (standard threads,
 * free split). The rounds run one after the other; inside a round, its four independent
 * computations are taken one by one, longest first, from an atomic counter by min(BENCH_CPU, 4)
 * threads (pthreads, the main thread included), each with its own integers.
 * The computations, on multiprecision naturals, each converted to decimal text: 6000! (f = f * k for
 * k = 2..6000), fib(100000) (a = a + b, then a and b swapped), sqrt(2) to 1000 decimals
 * (s = 2 * 10^2000, x = 14 * 10^999, twelve Newton steps x = (x + s / x) / 2) and e to 1000
 * decimals (term = 10^1010, e = term, then term = term / k and e = e + term for k = 1..459, and
 * e = e / 10^10). The four run r times; the lines of the last round are printed, then the total
 * length of the 4r decimal texts.
 * The arithmetic is written here: 32-bit limbs in base 2^32, least significant first, no leading
 * zero limb, in an array that realloc grows to twice its capacity at least; 64-bit intermediate
 * products and carries; one-pass addition, and multiplication and division by a one-limb number;
 * Knuth's algorithm D for the long division; decimal text by repeated division of a copy by 10^9. */
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define LINE 128 /* room for an output line */

/* A natural number: d[0..n) least significant limb first, d[n-1] != 0, n = 0 for zero. */
typedef struct {
    uint32_t *d;
    size_t n, cap;
} Big;

static void *xrealloc(void *p, size_t bytes) {
    p = realloc(p, bytes);
    if (p == NULL) {
        fputs("out of memory\n", stderr);
        exit(1);
    }
    return p;
}

/* Room for cap limbs: the array grows to twice its capacity at least. */
static void reserve(Big *x, size_t cap) {
    if (cap <= x->cap) return;
    if (cap < 2 * x->cap) cap = 2 * x->cap;
    x->d = xrealloc(x->d, cap * sizeof *x->d);
    x->cap = cap;
}

static void trim(Big *x) {
    while (x->n > 0 && x->d[x->n - 1] == 0) x->n--;
}

static Big small(uint32_t v) {
    Big x = {0};
    reserve(&x, 1);
    x.d[0] = v;
    x.n = 1;
    trim(&x);
    return x;
}

static Big clone(const Big *x) {
    Big y = {0};
    reserve(&y, x->n);
    if (x->n > 0) memcpy(y.d, x->d, x->n * sizeof *x->d);
    y.n = x->n;
    return y;
}

/* x = x + y: one pass, carry propagated. */
static void add(Big *x, const Big *y) {
    if (x->n < y->n) {
        reserve(x, y->n);
        memset(x->d + x->n, 0, (y->n - x->n) * sizeof *x->d);
        x->n = y->n;
    }
    uint64_t carry = 0;
    size_t i = 0;
    for (; i < y->n; i++) {
        uint64_t s = (uint64_t)x->d[i] + y->d[i] + carry;
        x->d[i] = (uint32_t)s;
        carry = s >> 32;
    }
    for (; i < x->n; i++) {
        uint64_t s = (uint64_t)x->d[i] + carry;
        x->d[i] = (uint32_t)s;
        carry = s >> 32;
    }
    if (carry != 0) {
        reserve(x, x->n + 1);
        x->d[x->n++] = (uint32_t)carry;
    }
}

/* x = x * m: one pass, 64-bit carry. */
static void mul_small(Big *x, uint32_t m) {
    uint64_t carry = 0;
    for (size_t i = 0; i < x->n; i++) {
        uint64_t p = (uint64_t)x->d[i] * m + carry;
        x->d[i] = (uint32_t)p;
        carry = p >> 32;
    }
    if (carry != 0) {
        reserve(x, x->n + 1);
        x->d[x->n++] = (uint32_t)carry;
    }
    trim(x); /* m = 0 */
}

/* x = x / m, returns x % m: one pass from the most significant limb. */
static uint32_t div_small(Big *x, uint32_t m) {
    uint64_t rem = 0;
    for (size_t i = x->n; i-- > 0;) {
        uint64_t cur = rem << 32 | x->d[i];
        x->d[i] = (uint32_t)(cur / m);
        rem = cur % m;
    }
    trim(x);
    return (uint32_t)rem;
}

/* Number of limbs, then limbs from the most significant. */
static int cmp(const Big *a, const Big *b) {
    if (a->n != b->n) return a->n < b->n ? -1 : 1;
    for (size_t i = a->n; i-- > 0;)
        if (a->d[i] != b->d[i]) return a->d[i] < b->d[i] ? -1 : 1;
    return 0;
}

/* a / b, truncated: Knuth's algorithm D (TAOCP vol. 2, 4.3.1) in base 2^32, on copies of a and b
 * shifted left until the top bit of b is set; a one-limb divisor goes through div_small. */
static Big divide(const Big *a, const Big *b) {
    if (b->n == 1) {
        Big q = clone(a);
        div_small(&q, b->d[0]);
        return q;
    }
    if (cmp(a, b) < 0) return (Big){0};
    size_t m = a->n, n = b->n;
    int s = __builtin_clz(b->d[n - 1]);
    /* The 64-bit shift gives 0 where a 32-bit shift by 32 (s = 0) would be undefined. */
    uint32_t *vn = xrealloc(NULL, n * sizeof *vn);
    for (size_t i = n - 1; i > 0; i--)
        vn[i] = b->d[i] << s | (uint32_t)((uint64_t)b->d[i - 1] >> (32 - s));
    vn[0] = b->d[0] << s;
    uint32_t *un = xrealloc(NULL, (m + 1) * sizeof *un);
    un[m] = (uint32_t)((uint64_t)a->d[m - 1] >> (32 - s));
    for (size_t i = m - 1; i > 0; i--)
        un[i] = a->d[i] << s | (uint32_t)((uint64_t)a->d[i - 1] >> (32 - s));
    un[0] = a->d[0] << s;
    Big q = {0};
    reserve(&q, m - n + 1);
    q.n = m - n + 1;
    uint64_t vtop = vn[n - 1], vnext = vn[n - 2];
    for (size_t j = m - n + 1; j-- > 0;) {
        /* Estimate from the two top limbs, corrected by the next limb of the divisor. */
        uint64_t top = (uint64_t)un[j + n] << 32 | un[j + n - 1];
        uint64_t qhat = top / vtop, rhat = top % vtop;
        while (qhat >> 32 != 0 || qhat * vnext > (rhat << 32 | un[j + n - 2])) {
            qhat--;
            rhat += vtop;
            if (rhat >> 32 != 0) break;
        }
        /* un[j..j+n] -= qhat * vn */
        uint32_t *u = un + j;
        uint64_t carry = 0, borrow = 0;
        for (size_t i = 0; i < n; i++) {
            uint64_t p = qhat * vn[i] + carry;
            carry = p >> 32;
            uint64_t t = (uint64_t)u[i] - (uint32_t)p - borrow;
            u[i] = (uint32_t)t;
            borrow = t >> 63;
        }
        uint64_t t = (uint64_t)u[n] - carry - borrow;
        u[n] = (uint32_t)t;
        if (t >> 63 != 0) {
            /* qhat was one too large: add the divisor back. */
            qhat--;
            carry = 0;
            for (size_t i = 0; i < n; i++) {
                uint64_t sum = (uint64_t)u[i] + vn[i] + carry;
                u[i] = (uint32_t)sum;
                carry = sum >> 32;
            }
            u[n] += (uint32_t)carry;
        }
        q.d[j] = (uint32_t)qhat;
    }
    trim(&q);
    free(vn);
    free(un);
    return q;
}

/* Decimal text: repeated division of a copy by 10^9, the chunks written from the last one, on 9
 * digits padded with zeros except the first. Returns the text, its length in *len. */
static char *text(const Big *x, size_t *len) {
    Big t = clone(x);
    /* 9.64 digits per limb: at most n * 10 / 9 + 2 chunks of 9 digits. */
    uint32_t *chunks = xrealloc(NULL, (x->n * 10 / 9 + 2) * sizeof *chunks);
    size_t k = 0;
    while (t.n > 0) chunks[k++] = div_small(&t, 1000000000);
    size_t size = 9 * k + 2;
    char *s = xrealloc(NULL, size);
    size_t n = (size_t)snprintf(s, size, "%u", k > 0 ? (unsigned)chunks[--k] : 0u);
    while (k > 0) n += (size_t)snprintf(s + n, size - n, "%09u", (unsigned)chunks[--k]);
    *len = n;
    free(chunks);
    free(t.d);
    return s;
}

/* 10^n: 1 multiplied n times by 10. */
static Big power10(int n) {
    Big x = small(1);
    for (int i = 0; i < n; i++) mul_small(&x, 10);
    return x;
}

static void decimals(char *line, const char *name, const char *t, size_t len) {
    snprintf(line, LINE, "%s: %c.%.10s ... %s", name, t[0], t + 1, t + len - 20);
}

/* Each computation writes its line and returns the length of its decimal text. */

static size_t factorial(char *line) {
    Big f = small(1);
    for (uint32_t k = 2; k <= 6000; k++) mul_small(&f, k);
    size_t len;
    char *t = text(&f, &len);
    unsigned sum = 0;
    for (size_t i = 0; i < len; i++) sum += (unsigned)(t[i] - '0');
    snprintf(line, LINE, "6000!: %zu digits, sum %u", len, sum);
    free(t);
    free(f.d);
    return len;
}

static size_t fibonacci(char *line) {
    Big a = small(0), b = small(1);
    for (int i = 0; i < 100000; i++) {
        add(&a, &b);
        Big c = a; /* swap the two arrays, without copying them */
        a = b;
        b = c;
    }
    size_t len;
    char *t = text(&a, &len);
    snprintf(line, LINE, "fib(100000): %zu digits, last %s", len, t + len - 20);
    free(t);
    free(a.d);
    free(b.d);
    return len;
}

static size_t sqrt2(char *line) {
    Big s = power10(2000);
    mul_small(&s, 2);
    Big x = power10(999);
    mul_small(&x, 14);
    for (int i = 0; i < 12; i++) {
        Big q = divide(&s, &x);
        add(&x, &q);
        div_small(&x, 2);
        free(q.d);
    }
    size_t len;
    char *t = text(&x, &len);
    decimals(line, "sqrt(2)", t, len);
    free(t);
    free(s.d);
    free(x.d);
    return len;
}

static size_t euler(char *line) {
    Big term = power10(1010);
    Big e = clone(&term);
    for (uint32_t k = 1; k <= 459; k++) {
        div_small(&term, k);
        add(&e, &term);
    }
    Big scale = power10(10);
    Big q = divide(&e, &scale);
    size_t len;
    char *t = text(&q, &len);
    decimals(line, "e", t, len);
    free(t);
    free(term.d);
    free(e.d);
    free(scale.d);
    free(q.d);
    return len;
}

typedef size_t (*Computation)(char *line);

/* The four computations of a round, longest first, each with the index of its line. */
static const struct {
    int line;
    Computation run;
} tasks[4] = {{1, fibonacci}, {0, factorial}, {2, sqrt2}, {3, euler}};

/* A round: the index of the next computation to take, then the line and the text length of each. */
typedef struct {
    atomic_int next;
    char lines[4][LINE];
    size_t lens[4];
} Round;

/* Takes the computations of the round one by one until none is left. */
static void *work(void *arg) {
    Round *round = arg;
    for (int i; (i = atomic_fetch_add_explicit(&round->next, 1, memory_order_relaxed)) < 4;)
        round->lens[tasks[i].line] = tasks[i].run(round->lines[tasks[i].line]);
    return NULL;
}

/* BENCH_CPU when it holds a positive number, else the processors online. */
static int threads(void) {
    const char *v = getenv("BENCH_CPU");
    int n = v != NULL ? atoi(v) : 0;
    if (n <= 0) n = (int)sysconf(_SC_NPROCESSORS_ONLN);
    return n > 0 ? n : 1;
}

int main(int argc, char **argv) {
    int r = argc > 1 ? atoi(argv[1]) : 1;
    int nt = threads();
    if (nt > 4) nt = 4;
    Round round = {0};
    pthread_t helpers[3];
    size_t digits = 0;
    for (int i = 0; i < r; i++) {
        atomic_store_explicit(&round.next, 0, memory_order_relaxed);
        for (int t = 0; t < nt - 1; t++) {
            if (pthread_create(&helpers[t], NULL, work, &round) != 0) {
                fputs("pthread_create failed\n", stderr);
                exit(1);
            }
        }
        work(&round);
        for (int t = 0; t < nt - 1; t++) pthread_join(helpers[t], NULL);
        for (int k = 0; k < 4; k++) digits += round.lens[k];
    }
    for (int k = 0; k < 4; k++) printf("%s\n", round.lines[k]);
    printf("digits: %zu\n", digits);
    return 0;
}
