/* bignums, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
 * 6000!, fib(100000), sqrt(2) and e to 1000 decimals on multiprecision integers (Newton and a
 * fixed-point series), each converted to decimal text, the whole repeated r times, with the
 * multiprecision integers of GMP (mpz_t): C has none in its standard library. */
#include <gmp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* "x.xxxxxxxxxx ... <last 20>" of the decimal text t read as t[0] "." t[1..]. */
static void decimals(char *line, const char *name, const char *t) {
    size_t n = strlen(t);
    sprintf(line, "%s: %c.%.10s ... %s", name, t[0], t + 1, t + n - 20);
}

static void factorial(char *line) {
    mpz_t f;
    mpz_init_set_ui(f, 1);
    for (unsigned long k = 2; k <= 6000; k++) mpz_mul_ui(f, f, k);
    char *t = mpz_get_str(NULL, 10, f);
    long sum = 0;
    for (char *c = t; *c; c++) sum += *c - '0';
    sprintf(line, "6000!: %zu digits, sum %ld", strlen(t), sum);
    free(t);
    mpz_clear(f);
}

static void fibonacci(char *line) {
    mpz_t a, b, c;
    mpz_init_set_ui(a, 0);
    mpz_init_set_ui(b, 1);
    mpz_init(c);
    for (int k = 0; k < 100000; k++) {
        mpz_add(c, a, b);
        mpz_set(a, b);
        mpz_set(b, c);
    }
    char *t = mpz_get_str(NULL, 10, a);
    size_t n = strlen(t);
    sprintf(line, "fib(100000): %zu digits, last %s", n, t + n - 20);
    free(t);
    mpz_clear(a);
    mpz_clear(b);
    mpz_clear(c);
}

static void sqrt2(char *line) {
    mpz_t s, x, q;
    mpz_init(s);
    mpz_ui_pow_ui(s, 10, 2000);           /* s = 2 * 10^2000 */
    mpz_mul_ui(s, s, 2);
    mpz_init(x);
    mpz_ui_pow_ui(x, 10, 999);            /* x = 14 * 10^999 (1.4) */
    mpz_mul_ui(x, x, 14);
    mpz_init(q);
    for (int k = 0; k < 12; k++) {        /* x = (x + s / x) / 2 */
        mpz_tdiv_q(q, s, x);
        mpz_add(x, x, q);
        mpz_tdiv_q_ui(x, x, 2);
    }
    char *t = mpz_get_str(NULL, 10, x);
    decimals(line, "sqrt(2)", t);
    free(t);
    mpz_clear(s);
    mpz_clear(x);
    mpz_clear(q);
}

static void euler(char *line) {
    mpz_t one, term, e;
    mpz_init(one);
    mpz_ui_pow_ui(one, 10, 1010);          /* fixed point: 1010 decimals */
    mpz_init_set(term, one);
    mpz_init_set(e, one);
    for (unsigned long k = 1; k < 460; k++) { /* term = term / k ; e = e + term */
        mpz_tdiv_q_ui(term, term, k);
        mpz_add(e, e, term);
    }
    mpz_ui_pow_ui(one, 10, 10);           /* keep 1000 decimals */
    mpz_tdiv_q(e, e, one);
    char *t = mpz_get_str(NULL, 10, e);
    decimals(line, "e", t);
    free(t);
    mpz_clear(one);
    mpz_clear(term);
    mpz_clear(e);
}

int main(int argc, char **argv) {
    int r = argc > 1 ? atoi(argv[1]) : 1;
    char lines[4][128];
    for (int i = 0; i < r; i++) {
        factorial(lines[0]);
        fibonacci(lines[1]);
        sqrt2(lines[2]);
        euler(lines[3]);
    }
    for (int i = 0; i < 4; i++) printf("%s\n", lines[i]);
    return 0;
}
