/* pidigits, optimized table (see SPEC.md, section 5.4): the program of the single-thread table, since no
 * feature of the optimized table applies to this sequential computation; as there (see
 * single/README.md): the spigot of Gibbons (num, acc, den), one term per step and one digit test
 * with two divisions, with the multiprecision arithmetic written here: magnitudes in 32-bit limbs
 * (base 2^32, least significant first) in a growable array plus a sign for acc, 64-bit
 * intermediate products, schoolbook operations, Knuth's algorithm D for the long division. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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

/* x -= y, x >= y */
static void sub(Big *x, const Big *y) {
    uint64_t borrow = 0;
    for (size_t i = 0; i < x->n; i++) {
        uint64_t t = (uint64_t)x->d[i] - (i < y->n ? y->d[i] : 0) - borrow;
        x->d[i] = (uint32_t)t;
        borrow = t >> 63;
    }
    trim(x);
}

/* x = y - x, y >= x */
static void rsub(Big *x, const Big *y) {
    reserve(x, y->n);
    uint64_t borrow = 0;
    for (size_t i = 0; i < y->n; i++) {
        uint64_t t = (uint64_t)y->d[i] - (i < x->n ? x->d[i] : 0) - borrow;
        x->d[i] = (uint32_t)t;
        borrow = t >> 63;
    }
    x->n = y->n;
    trim(x);
}

/* (x, *xneg) += (y, yneg): signed addition of magnitude and sign */
static void add_signed(Big *x, int *xneg, const Big *y, int yneg) {
    if (*xneg == yneg) add(x, y);
    else if (cmp(x, y) >= 0) sub(x, y);
    else {
        rsub(x, y);
        *xneg = yneg;
    }
    if (x->n == 0) *xneg = 0;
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

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 27;
    Big num = {0}, acc = {0}, den = {0}, d3 = {0}, d4 = {0}, t = {0};
    int accneg = 0;
    set_small(&num, 1);
    set_small(&acc, 0);
    set_small(&den, 1);
    char line[11];
    int i = 0;
    for (uint32_t k = 1; i < n; k++) {
        uint32_t k2 = 2 * k + 1;
        mul_small(&t, &num, 2);              /* acc = (acc + 2 num) * k2 */
        add_signed(&acc, &accneg, &t, 0);
        mul_small(&acc, &acc, k2);
        mul_small(&den, &den, k2);           /* den = den * k2 */
        mul_small(&num, &num, k);            /* num = num * k */
        if (accneg || cmp(&num, &acc) > 0) continue;
        mul_small(&d3, &num, 3);             /* d3 = (3 num + acc) / den */
        add(&d3, &acc);
        divide(&d3, &d3, &den);
        mul_small(&d4, &num, 4);             /* d4 = (4 num + acc) / den */
        add(&d4, &acc);
        divide(&d4, &d4, &den);
        if (cmp(&d3, &d4) != 0) continue;
        uint32_t digit = d3.n > 0 ? d3.d[0] : 0;
        line[i % 10] = (char)('0' + digit);
        i++;
        if (i % 10 == 0) printf("%.10s\t:%d\n", line, i);
        mul_small(&t, &den, digit);          /* acc = (acc - digit den) * 10 */
        add_signed(&acc, &accneg, &t, 1);
        mul_small(&acc, &acc, 10);
        mul_small(&num, &num, 10);           /* num = num * 10 */
    }
    if (i % 10 != 0) {
        for (int j = i % 10; j < 10; j++) line[j] = ' ';
        printf("%.10s\t:%d\n", line, i);
    }
    return 0;
}
