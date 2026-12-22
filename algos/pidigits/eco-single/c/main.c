/* pidigits, eco-single (SPEC.md, annex A.10): Gibbons' spigot on the mpz_t of GMP (C has no
 * multiprecision integers in its standard library), multiplications by a small integer through
 * mpz_mul_ui. For each term k: acc = (acc + 2 * num) * (2k + 1), den = den * (2k + 1),
 * num = num * k; when num <= acc, d3 = (3 * num + acc) / den and d4 = (4 * num + acc) / den; when
 * they agree, d3 is the next digit, printed (10 a line, then a tab and the count) and taken out:
 * acc = (acc - d3 * den) * 10, num = num * 10. */
#include <gmp.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 27;
    mpz_t num, acc, den, t, d3, d4;
    mpz_init_set_ui(num, 1);
    mpz_init_set_ui(acc, 0);
    mpz_init_set_ui(den, 1);
    mpz_inits(t, d3, d4, NULL);
    unsigned long k = 0;
    int i = 0;
    while (i < n) {
        k++;
        unsigned long k2 = 2 * k + 1;
        mpz_mul_ui(t, num, 2); /* acc = (acc + 2 * num) * k2 */
        mpz_add(acc, acc, t);
        mpz_mul_ui(acc, acc, k2);
        mpz_mul_ui(den, den, k2);
        mpz_mul_ui(num, num, k);
        if (mpz_cmp(num, acc) > 0) continue;
        mpz_mul_ui(d3, num, 3); /* d3 = (3 * num + acc) / den, truncated */
        mpz_add(d3, d3, acc);
        mpz_tdiv_q(d3, d3, den);
        mpz_mul_ui(d4, num, 4); /* d4 = (4 * num + acc) / den */
        mpz_add(d4, d4, acc);
        mpz_tdiv_q(d4, d4, den);
        if (mpz_cmp(d3, d4) != 0) continue;
        unsigned long digit = mpz_get_ui(d3);
        putchar('0' + (int)digit);
        i++;
        if (i % 10 == 0) printf("\t:%d\n", i);
        mpz_mul_ui(t, den, digit); /* acc = (acc - d3 * den) * 10 */
        mpz_sub(acc, acc, t);
        mpz_mul_ui(acc, acc, 10);
        mpz_mul_ui(num, num, 10);
    }
    if (i % 10 != 0) printf("%*s\t:%d\n", 10 - i % 10, "", i);
    return 0;
}
