/* bignums, optimized table (see SPEC.md, section 5.4): the single-thread algorithm, with the 4r
 * computations (four per round, every round independent) taken one by one from an atomic counter by
 * BENCH_CPU threads (pthreads); the lines of the last round are printed. As in the single-thread
 * table (see single/README.md): 6000!, fib(100000), sqrt(2) and e to 1000 decimals on
 * multiprecision integers (Newton and a fixed-point series), each converted to decimal text, the
 * whole repeated r times, with the multiprecision arithmetic written here: magnitudes in 32-bit
 * limbs (base 2^32, least significant first) in a growable array, 64-bit intermediate products,
 * schoolbook operations, Knuth's algorithm D for the long division, decimal text by repeated
 * division by 10^9. */
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* A natural number: d[0..n) least significant limb first, d[n-1] != 0, n = 0 for zero. */
typedef struct { uint32_t *d; size_t n, cap; } Big;

static void reserve(Big *x, size_t cap) {
    if (cap <= x->cap) return;
    if (cap < 2 * x->cap) cap = 2 * x->cap;
    x->d = realloc(x->d, cap * sizeof *x->d);
    x->cap = cap;
}

static void trim(Big *x) {
    while (x->n > 0 && x->d[x->n - 1] == 0) x->n--;
}

static void set_small(Big *x, uint32_t v) {
    reserve(x, 1);
    x->d[0] = v;
    x->n = 1;
    trim(x);
}

static void copy(Big *x, const Big *y) {
    if (x == y) return;
    reserve(x, y->n);
    memcpy(x->d, y->d, y->n * sizeof *y->d);
    x->n = y->n;
}

static int cmp(const Big *a, const Big *b) {
    if (a->n != b->n) return a->n < b->n ? -1 : 1;
    for (size_t i = a->n; i-- > 0;)
        if (a->d[i] != b->d[i]) return a->d[i] < b->d[i] ? -1 : 1;
    return 0;
}

/* x += y */
static void add(Big *x, const Big *y) {
    size_t n = x->n > y->n ? x->n : y->n;
    reserve(x, n + 1);
    uint64_t carry = 0;
    for (size_t i = 0; i < n; i++) {
        uint64_t s = carry + (i < x->n ? x->d[i] : 0) + (i < y->n ? y->d[i] : 0);
        x->d[i] = (uint32_t)s;
        carry = s >> 32;
    }
    x->d[n] = (uint32_t)carry;
    x->n = n + 1;
    trim(x);
}

/* x = a * m (x may be a) */
static void mul_small(Big *x, const Big *a, uint32_t m) {
    size_t n = a->n;
    reserve(x, n + 1);
    uint64_t carry = 0;
    for (size_t i = 0; i < n; i++) {
        uint64_t p = (uint64_t)a->d[i] * m + carry;
        x->d[i] = (uint32_t)p;
        carry = p >> 32;
    }
    x->d[n] = (uint32_t)carry;
    x->n = n + 1;
    trim(x);
}

/* x = x / m, returns x % m */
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

/* q = a / b (truncated), Knuth's algorithm D; q may be a, not b. */
static void divide(Big *q, const Big *a, const Big *b) {
    if (b->n == 1) {
        copy(q, a);
        div_small(q, b->d[0]);
        return;
    }
    if (cmp(a, b) < 0) {
        q->n = 0;
        return;
    }
    size_t m = a->n, n = b->n;
    int s = __builtin_clz(b->d[n - 1]);
    uint32_t *vn = malloc(n * sizeof *vn), *un = malloc((m + 1) * sizeof *un);
    for (size_t i = n - 1; i > 0; i--)
        vn[i] = b->d[i] << s | (uint32_t)((uint64_t)b->d[i - 1] >> (32 - s));
    vn[0] = b->d[0] << s;
    un[m] = (uint32_t)((uint64_t)a->d[m - 1] >> (32 - s));
    for (size_t i = m - 1; i > 0; i--)
        un[i] = a->d[i] << s | (uint32_t)((uint64_t)a->d[i - 1] >> (32 - s));
    un[0] = a->d[0] << s;
    reserve(q, m - n + 1);
    uint64_t vtop = vn[n - 1], vnext = vn[n - 2];
    for (size_t j = m - n + 1; j-- > 0;) {
        uint64_t num = (uint64_t)un[j + n] << 32 | un[j + n - 1];
        uint64_t qhat = num / vtop, rhat = num % vtop;
        while (qhat >> 32 || qhat * vnext > (rhat << 32 | un[j + n - 2])) {
            qhat--;
            rhat += vtop;
            if (rhat >> 32) break;
        }
        uint64_t carry = 0, borrow = 0;
        for (size_t i = 0; i < n; i++) {
            uint64_t p = qhat * vn[i] + carry;
            carry = p >> 32;
            uint64_t t = (uint64_t)un[i + j] - (uint32_t)p - borrow;
            un[i + j] = (uint32_t)t;
            borrow = t >> 63;
        }
        uint64_t t = (uint64_t)un[j + n] - carry - borrow;
        un[j + n] = (uint32_t)t;
        if (t >> 63) { /* qhat was one too large: add the divisor back */
            qhat--;
            carry = 0;
            for (size_t i = 0; i < n; i++) {
                uint64_t u = (uint64_t)un[i + j] + vn[i] + carry;
                un[i + j] = (uint32_t)u;
                carry = u >> 32;
            }
            un[j + n] += (uint32_t)carry;
        }
        q->d[j] = (uint32_t)qhat;
    }
    q->n = m - n + 1;
    trim(q);
    free(vn);
    free(un);
}

/* Decimal text of x, by repeated division of a copy by 10^9. */
static char *to_text(const Big *x) {
    Big t = {0};
    copy(&t, x);
    uint32_t *chunks = malloc((x->n * 10 / 9 + 2) * sizeof *chunks);
    size_t k = 0;
    while (t.n > 0) chunks[k++] = div_small(&t, 1000000000);
    char *s = malloc(9 * k + 2), *p = s;
    if (k == 0) p += sprintf(p, "0");
    else p += sprintf(p, "%u", chunks[--k]);
    while (k > 0) p += sprintf(p, "%09u", chunks[--k]);
    free(chunks);
    free(t.d);
    return s;
}

static void power10(Big *x, int e) {
    set_small(x, 1);
    for (int i = 0; i < e; i++) mul_small(x, x, 10);
}

/* "x.xxxxxxxxxx ... <last 20>" of the decimal text t read as t[0] "." t[1..]. */
static void decimals(char *line, const char *name, const char *t) {
    size_t n = strlen(t);
    sprintf(line, "%s: %c.%.10s ... %s", name, t[0], t + 1, t + n - 20);
}

static void factorial(char *line) {
    Big f = {0};
    set_small(&f, 1);
    for (uint32_t k = 2; k <= 6000; k++) mul_small(&f, &f, k);
    char *t = to_text(&f);
    long sum = 0;
    for (char *c = t; *c; c++) sum += *c - '0';
    sprintf(line, "6000!: %zu digits, sum %ld", strlen(t), sum);
    free(t);
    free(f.d);
}

static void fibonacci(char *line) {
    Big a = {0}, b = {0};
    set_small(&a, 0);
    set_small(&b, 1);
    for (int k = 0; k < 100000; k++) { /* (a, b) = (b, a + b) */
        add(&a, &b);
        Big c = a;
        a = b;
        b = c;
    }
    char *t = to_text(&a);
    size_t n = strlen(t);
    sprintf(line, "fib(100000): %zu digits, last %s", n, t + n - 20);
    free(t);
    free(a.d);
    free(b.d);
}

static void sqrt2(char *line) {
    Big s = {0}, x = {0}, q = {0};
    power10(&s, 2000);                    /* s = 2 * 10^2000 */
    mul_small(&s, &s, 2);
    power10(&x, 999);                     /* x = 14 * 10^999 (1.4) */
    mul_small(&x, &x, 14);
    for (int k = 0; k < 12; k++) {        /* x = (x + s / x) / 2 */
        divide(&q, &s, &x);
        add(&x, &q);
        div_small(&x, 2);
    }
    char *t = to_text(&x);
    decimals(line, "sqrt(2)", t);
    free(t);
    free(s.d);
    free(x.d);
    free(q.d);
}

static void euler(char *line) {
    Big one = {0}, term = {0}, e = {0};
    power10(&one, 1010);                  /* fixed point: 1010 decimals */
    copy(&term, &one);
    copy(&e, &one);
    for (uint32_t k = 1; k < 460; k++) {  /* term = term / k ; e = e + term */
        div_small(&term, k);
        add(&e, &term);
    }
    power10(&one, 10);                    /* keep 1000 decimals */
    divide(&e, &e, &one);
    char *t = to_text(&e);
    decimals(line, "e", t);
    free(t);
    free(one.d);
    free(term.d);
    free(e.d);
}

static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    return t > 0 ? t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

static char (*rounds)[4][128];
static long tasks;
static atomic_long next;

static void *worker(void *arg) {
    (void)arg;
    for (long j; (j = atomic_fetch_add(&next, 1)) < tasks;) {
        char *line = rounds[j / 4][j % 4];
        switch (j % 4) {
        case 0: factorial(line); break;
        case 1: fibonacci(line); break;
        case 2: sqrt2(line); break;
        default: euler(line);
        }
    }
    return NULL;
}

int main(int argc, char **argv) {
    int r = argc > 1 ? atoi(argv[1]) : 1;
    if (r < 1) r = 1;
    rounds = malloc((size_t)r * sizeof *rounds);
    tasks = 4L * r;
    int nt = threads();
    pthread_t *th = malloc((size_t)nt * sizeof *th);
    for (int i = 0; i < nt; i++) pthread_create(&th[i], NULL, worker, NULL);
    for (int i = 0; i < nt; i++) pthread_join(th[i], NULL);
    for (int i = 0; i < 4; i++) printf("%s\n", rounds[r - 1][i]);
    free(th);
    free(rounds);
    return 0;
}
