/* pidigits, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
 * the spigot of Gibbons (num, acc, den), one term per step and one digit test with two
 * divisions, with the multiprecision integers of GMP (mpz_t): C has none in its standard library. */
#include <gmp.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 27;
    mpz_t num, acc, den, d3, d4;
    mpz_init_set_ui(num, 1);
    mpz_init_set_ui(acc, 0);
    mpz_init_set_ui(den, 1);
    mpz_init(d3);
    mpz_init(d4);
    char line[11];
    int i = 0;
    for (unsigned long k = 1; i < n; k++) {
        unsigned long k2 = 2 * k + 1;
        mpz_addmul_ui(acc, num, 2);          /* acc = (acc + 2 num) * k2 */
        mpz_mul_ui(acc, acc, k2);
        mpz_mul_ui(den, den, k2);            /* den = den * k2 */
        mpz_mul_ui(num, num, k);             /* num = num * k */
        if (mpz_cmp(num, acc) > 0) continue;
        mpz_mul_ui(d3, num, 3);              /* d3 = (3 num + acc) / den */
        mpz_add(d3, d3, acc);
        mpz_tdiv_q(d3, d3, den);
        mpz_mul_ui(d4, num, 4);              /* d4 = (4 num + acc) / den */
        mpz_add(d4, d4, acc);
        mpz_tdiv_q(d4, d4, den);
        if (mpz_cmp(d3, d4) != 0) continue;
        unsigned long digit = mpz_get_ui(d3);
        line[i % 10] = (char)('0' + digit);
        i++;
        if (i % 10 == 0) printf("%.10s\t:%d\n", line, i);
        mpz_submul_ui(acc, den, digit);      /* acc = (acc - digit den) * 10 */
        mpz_mul_ui(acc, acc, 10);
        mpz_mul_ui(num, num, 10);            /* num = num * 10 */
    }
    if (i % 10 != 0) {
        for (int j = i % 10; j < 10; j++) line[j] = ' ';
        printf("%.10s\t:%d\n", line, i);
    }
    return 0;
}
