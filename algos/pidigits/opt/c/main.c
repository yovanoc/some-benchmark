/* pidigits, opt (SPEC.md, §5.4 and annex A.10): a copy of the single program. The spigot is
 * sequential, each term needing the previous one, and no family of §5.4 is expected to win 3 % on
 * it: see JOURNAL.md, opt table. The single's description follows.
 *
 * pidigits, single (SPEC.md, annex A.10): Gibbons' spigot on multiprecision integers. For each term
 * k: acc = (acc + 2 * num) * (2k + 1), den = den * (2k + 1), num = num * k; when num <= acc, two
 * long divisions d3 = (3 * num + acc) / den and d4 = (4 * num + acc) / den; when they agree, d3 is
 * the next digit, printed (10 a line, then a tab and the count) and taken out:
 * acc = (acc - d3 * den) * 10, num = num * 10.
 * The arithmetic is written here: magnitudes in 32-bit limbs in base 2^32, least significant first,
 * no leading zero limb, in an array that at least doubles when it runs out of room, plus a sign
 * that only acc uses; the six numbers acc, num, den, t, d3 and d4 are created once and every
 * operation writes its result into the array of its variable; 64-bit intermediate products and
 * carries; one-pass addition and subtraction, multiplication by a one-limb number; Knuth's
 * algorithm D for the long division, whose normalized copies are the only arrays allocated in the
 * loop. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* An integer: magnitude d[0..n) least significant limb first, d[n - 1] != 0, n = 0 for zero, in
 * cap allocated limbs; a sign (zero is positive). */
typedef struct {
    uint32_t *d;
    size_t n, cap;
    int neg;
} Big;

static void *alloc_or_die(void *p) {
    if (!p) {
        fputs("out of memory\n", stderr);
        exit(1);
    }
    return p;
}

/* Room for len limbs: the array at least doubles. */
static void reserve(Big *x, size_t len) {
    if (len <= x->cap) return;
    size_t cap = 2 * x->cap > len ? 2 * x->cap : len;
    x->d = alloc_or_die(realloc(x->d, cap * sizeof *x->d));
    x->cap = cap;
}

static void trim(Big *x) {
    while (x->n > 0 && x->d[x->n - 1] == 0) x->n--;
}

static void push(Big *x, uint32_t v) {
    reserve(x, x->n + 1);
    x->d[x->n++] = v;
}

static Big small(uint32_t v) {
    Big x = {0};
    push(&x, v);
    trim(&x);
    return x;
}

/* Magnitudes: number of limbs, then limbs from the most significant. */
static int cmp_abs(const Big *a, const Big *b) {
    if (a->n != b->n) return a->n < b->n ? -1 : 1;
    for (size_t i = a->n; i-- > 0;)
        if (a->d[i] != b->d[i]) return a->d[i] < b->d[i] ? -1 : 1;
    return 0;
}

/* Sign, then magnitudes. */
static int cmp(const Big *a, const Big *b) {
    if (a->neg != b->neg) return a->neg ? -1 : 1;
    return a->neg ? cmp_abs(b, a) : cmp_abs(a, b);
}

/* |x| = |x| + |y|: one pass, carry propagated. */
static void add_abs(Big *x, const Big *y) {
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
    if (carry != 0) push(x, (uint32_t)carry);
}

/* |x| = |x| - |y|, |x| >= |y|: one pass, borrow propagated. */
static void sub_abs(Big *x, const Big *y) {
    uint64_t borrow = 0;
    size_t i = 0;
    for (; i < y->n; i++) {
        uint64_t t = (uint64_t)x->d[i] - y->d[i] - borrow;
        x->d[i] = (uint32_t)t;
        borrow = t >> 63;
    }
    for (; i < x->n; i++) {
        uint64_t t = (uint64_t)x->d[i] - borrow;
        x->d[i] = (uint32_t)t;
        borrow = t >> 63;
    }
    trim(x);
}

/* |x| = |y| - |x|, |y| >= |x|: one pass, borrow propagated. */
static void rsub_abs(Big *x, const Big *y) {
    reserve(x, y->n);
    memset(x->d + x->n, 0, (y->n - x->n) * sizeof *x->d);
    x->n = y->n;
    uint64_t borrow = 0;
    for (size_t i = 0; i < y->n; i++) {
        uint64_t t = (uint64_t)y->d[i] - x->d[i] - borrow;
        x->d[i] = (uint32_t)t;
        borrow = t >> 63;
    }
    trim(x);
}

/* x = x + y (yneg 0) or x - y (yneg 1), y >= 0: equal signs add the magnitudes, else the smaller
 * magnitude is subtracted from the larger, which gives its sign. */
static void add_signed(Big *x, const Big *y, int yneg) {
    if (x->neg == yneg) {
        add_abs(x, y);
    } else if (cmp_abs(x, y) >= 0) {
        sub_abs(x, y);
    } else {
        rsub_abs(x, y);
        x->neg = yneg;
    }
    if (x->n == 0) x->neg = 0;
}

/* x = a * m, a >= 0, x other than a: one pass, 64-bit carry. */
static void mul_from(Big *x, const Big *a, uint32_t m) {
    reserve(x, a->n);
    x->n = a->n;
    uint64_t carry = 0;
    for (size_t i = 0; i < a->n; i++) {
        uint64_t p = (uint64_t)a->d[i] * m + carry;
        x->d[i] = (uint32_t)p;
        carry = p >> 32;
    }
    if (carry != 0) push(x, (uint32_t)carry);
    trim(x); /* m = 0 */
}

/* x = x * m: one pass, 64-bit carry; the sign stays. */
static void mul_small(Big *x, uint32_t m) {
    uint64_t carry = 0;
    for (size_t i = 0; i < x->n; i++) {
        uint64_t p = (uint64_t)x->d[i] * m + carry;
        x->d[i] = (uint32_t)p;
        carry = p >> 32;
    }
    if (carry != 0) push(x, (uint32_t)carry);
    trim(x); /* m = 0 */
}

/* x = x / m, x >= 0: one pass from the most significant limb. */
static void div_small(Big *x, uint32_t m) {
    uint64_t rem = 0;
    for (size_t i = x->n; i-- > 0;) {
        uint64_t cur = rem << 32 | x->d[i];
        x->d[i] = (uint32_t)(cur / m);
        rem = cur % m;
    }
    trim(x);
}

/* x = x / b, x >= 0 and b > 0, truncated: 0 if x < b, div_small if b has one limb, else Knuth's
 * algorithm D (TAOCP vol. 2, 4.3.1) in base 2^32 on copies of x and b shifted left until the top
 * bit of b is set, the quotient written into x's array. */
static void divide(Big *x, const Big *b) {
    if (cmp(x, b) < 0) {
        x->n = 0;
        return;
    }
    if (b->n == 1) {
        div_small(x, b->d[0]);
        return;
    }
    size_t m = x->n, n = b->n;
    int s = __builtin_clz(b->d[n - 1]);
    /* The 64-bit shift gives 0 where a 32-bit shift by 32 (s = 0) would be undefined. */
    uint32_t *vn = alloc_or_die(malloc(n * sizeof *vn));
    for (size_t i = n - 1; i > 0; i--)
        vn[i] = b->d[i] << s | (uint32_t)((uint64_t)b->d[i - 1] >> (32 - s));
    vn[0] = b->d[0] << s;
    const uint32_t *a = x->d;
    uint32_t *un = alloc_or_die(malloc((m + 1) * sizeof *un));
    un[m] = (uint32_t)((uint64_t)a[m - 1] >> (32 - s));
    for (size_t i = m - 1; i > 0; i--)
        un[i] = a[i] << s | (uint32_t)((uint64_t)a[i - 1] >> (32 - s));
    un[0] = a[0] << s;
    x->n = m - n + 1; /* every quotient limb is written below */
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
                uint64_t w = (uint64_t)u[i] + vn[i] + carry;
                u[i] = (uint32_t)w;
                carry = w >> 32;
            }
            u[n] += (uint32_t)carry;
        }
        x->d[j] = (uint32_t)qhat;
    }
    trim(x);
    free(vn);
    free(un);
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 27;
    Big num = small(1), acc = small(0), den = small(1), t = small(0), d3 = small(0), d4 = small(0);
    uint32_t k = 0;
    int i = 0;
    while (i < n) {
        k++;
        uint32_t k2 = 2 * k + 1;
        mul_from(&t, &num, 2); /* acc = (acc + 2 * num) * k2 */
        add_signed(&acc, &t, 0);
        mul_small(&acc, k2);
        mul_small(&den, k2);
        mul_small(&num, k);
        if (cmp(&num, &acc) > 0) continue;
        mul_from(&d3, &num, 3); /* d3 = (3 * num + acc) / den, acc >= num > 0 here */
        add_abs(&d3, &acc);
        divide(&d3, &den);
        mul_from(&d4, &num, 4); /* d4 = (4 * num + acc) / den */
        add_abs(&d4, &acc);
        divide(&d4, &den);
        if (cmp(&d3, &d4) != 0) continue;
        uint32_t digit = d3.n > 0 ? d3.d[0] : 0;
        putchar('0' + (int)digit);
        i++;
        if (i % 10 == 0) printf("\t:%d\n", i);
        mul_from(&t, &den, digit); /* acc = (acc - d3 * den) * 10 */
        add_signed(&acc, &t, 1);
        mul_small(&acc, 10);
        mul_small(&num, 10);
    }
    if (i % 10 != 0) printf("%*s\t:%d\n", 10 - i % 10, "", i);
    return 0;
}
