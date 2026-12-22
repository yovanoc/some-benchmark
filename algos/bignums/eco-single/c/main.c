/* bignums, eco-single (SPEC.md, annex A.1): four computations on the mpz_t of GMP (C has no
 * multiprecision integers in its standard library), each converted to decimal text by the library
 * (mpz_get_str): 6000! (f = f * k for k = 2..6000), fib(100000) ((a, b) = (b, a + b): mpz_add,
 * then mpz_swap), sqrt(2) to 1000 decimals (s = 2 * 10^2000, x = 14 * 10^999, twelve Newton steps
 * x = (x + s / x) / 2) and e to 1000 decimals (term = 10^1010, e = term, then term = term / k and
 * e = e + term for k = 1..459, and e = e / 10^10), with truncated divisions; a multiplication or a
 * division by a small integer goes through mpz_mul_ui or mpz_tdiv_q_ui. The four run r times on one
 * thread; the lines of the last round are printed, then the total length of the 4r decimal texts. */
#include <gmp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define LINE 128 /* room for an output line */

static void decimals(char *line, const char *name, const char *t, size_t len) {
    snprintf(line, LINE, "%s: %c.%.10s ... %s", name, t[0], t + 1, t + len - 20);
}

/* Each computation writes its line and returns the length of its decimal text (mpz_get_str with a
 * NULL buffer allocates it with GMP's default allocation functions: malloc, hence free). */

static size_t factorial(char *line) {
    mpz_t f;
    mpz_init_set_ui(f, 1);
    for (unsigned long k = 2; k <= 6000; k++) mpz_mul_ui(f, f, k);
    char *t = mpz_get_str(NULL, 10, f);
    size_t len = strlen(t);
    unsigned sum = 0;
    for (size_t i = 0; i < len; i++) sum += (unsigned)(t[i] - '0');
    snprintf(line, LINE, "6000!: %zu digits, sum %u", len, sum);
    free(t);
    mpz_clear(f);
    return len;
}

static size_t fibonacci(char *line) {
    mpz_t a, b;
    mpz_init_set_ui(a, 0);
    mpz_init_set_ui(b, 1);
    for (int i = 0; i < 100000; i++) { /* (a, b) = (b, a + b) */
        mpz_add(a, a, b);
        mpz_swap(a, b);
    }
    char *t = mpz_get_str(NULL, 10, a);
    size_t len = strlen(t);
    snprintf(line, LINE, "fib(100000): %zu digits, last %s", len, t + len - 20);
    free(t);
    mpz_clear(a);
    mpz_clear(b);
    return len;
}

static size_t sqrt2(char *line) {
    mpz_t s, x, q;
    mpz_init(s);
    mpz_ui_pow_ui(s, 10, 2000);
    mpz_mul_ui(s, s, 2);
    mpz_init(x);
    mpz_ui_pow_ui(x, 10, 999);
    mpz_mul_ui(x, x, 14);
    mpz_init(q);
    for (int i = 0; i < 12; i++) { /* x = (x + s / x) / 2 */
        mpz_tdiv_q(q, s, x);
        mpz_add(x, x, q);
        mpz_tdiv_q_ui(x, x, 2);
    }
    char *t = mpz_get_str(NULL, 10, x);
    size_t len = strlen(t);
    decimals(line, "sqrt(2)", t, len);
    free(t);
    mpz_clear(s);
    mpz_clear(x);
    mpz_clear(q);
    return len;
}

static size_t euler(char *line) {
    mpz_t term, e, scale;
    mpz_init(term);
    mpz_ui_pow_ui(term, 10, 1010);
    mpz_init_set(e, term);
    for (unsigned long k = 1; k <= 459; k++) { /* term = term / k ; e = e + term */
        mpz_tdiv_q_ui(term, term, k);
        mpz_add(e, e, term);
    }
    mpz_init(scale);
    mpz_ui_pow_ui(scale, 10, 10);
    mpz_tdiv_q(e, e, scale);
    char *t = mpz_get_str(NULL, 10, e);
    size_t len = strlen(t);
    decimals(line, "e", t, len);
    free(t);
    mpz_clear(term);
    mpz_clear(e);
    mpz_clear(scale);
    return len;
}

int main(int argc, char **argv) {
    int r = argc > 1 ? atoi(argv[1]) : 1;
    char lines[4][LINE] = {{0}};
    size_t digits = 0;
    for (int i = 0; i < r; i++) {
        digits += factorial(lines[0]);
        digits += fibonacci(lines[1]);
        digits += sqrt2(lines[2]);
        digits += euler(lines[3]);
    }
    for (int i = 0; i < 4; i++) printf("%s\n", lines[i]);
    printf("digits: %zu\n", digits);
    return 0;
}
