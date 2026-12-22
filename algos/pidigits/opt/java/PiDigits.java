// pidigits, opt (SPEC.md, §5.4 and annex A.10): a copy of the single program (java-single),
// the case §5.4 expects for pidigits: the spigot is sequential, each term needing the previous one
// (see JOURNAL.md, opt table). The single's description follows.
//
// pidigits, single (SPEC.md, annex A.10): Gibbons' spigot on multiprecision integers. For each term
// k: acc = (acc + 2 * num) * (2k + 1), den = den * (2k + 1), num = num * k; when num <= acc, two
// long divisions d3 = (3 * num + acc) / den and d4 = (4 * num + acc) / den; when they agree, d3 is
// the next digit, printed (10 a line, then a tab and the count) and taken out:
// acc = (acc - d3 * den) * 10, num = num * 10.
// The arithmetic is written here: magnitudes in 32-bit limbs in base 2^32, least significant first,
// no leading zero limb, in an array that at least doubles when it runs out of room, plus a sign
// that only acc uses; the six numbers acc, num, den, t, d3 and d4 are created once and every
// operation writes its result into the array of its variable; 64-bit intermediate products and
// carries; one-pass addition and subtraction, multiplication by a one-limb number; Knuth's
// algorithm D for the long division, whose normalized copies are the only arrays allocated in the
// loop. Java has no unsigned int: a limb is an int read as unsigned (masked with M into a long),
// and the two-limb values of the division, which can pass Long.MAX_VALUE, are divided and
// compared as unsigned.

import java.io.BufferedOutputStream;
import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;

public final class PiDigits {
    static final long M = 0xFFFFFFFFL;

    /**
     * An integer: magnitude d[0..n), least significant limb first, d[n - 1] != 0 (n = 0 for zero), and a sign (zero
     * is positive).
     */
    static final class Big {
        int[] d;
        int n;
        boolean neg;

        Big(int v) {
            d = new int[] {v};
            n = 1;
            trim();
        }

        void trim() {
            while (n > 0 && d[n - 1] == 0) n--;
        }

        /**
         * Sets the length to len limbs, the first ones kept and the new ones zero; the array at least doubles when it
         * runs out of room.
         */
        void resize(int len) {
            if (len > d.length) d = Arrays.copyOf(d, Math.max(len, 2 * d.length));
            if (len > n) Arrays.fill(d, n, len, 0);
            n = len;
        }

        void push(int v) {
            resize(n + 1);
            d[n - 1] = v;
        }

        /** |this| = |this| + |y|: one pass, carry propagated. */
        void addAbs(Big y) {
            if (n < y.n) resize(y.n);
            int[] x = d, yd = y.d;
            long carry = 0;
            int i = 0;
            for (; i < y.n; i++) {
                long s = (x[i] & M) + (yd[i] & M) + carry;
                x[i] = (int) s;
                carry = s >>> 32;
            }
            for (; i < n; i++) {
                long s = (x[i] & M) + carry;
                x[i] = (int) s;
                carry = s >>> 32;
            }
            if (carry != 0) push((int) carry);
        }

        /** |this| = |this| - |y|, |this| >= |y|: one pass, borrow propagated. */
        void subAbs(Big y) {
            int[] x = d, yd = y.d;
            long borrow = 0;
            int i = 0;
            for (; i < y.n; i++) {
                long t = (x[i] & M) - (yd[i] & M) - borrow;
                x[i] = (int) t;
                borrow = t >>> 63;
            }
            for (; i < n; i++) {
                long t = (x[i] & M) - borrow;
                x[i] = (int) t;
                borrow = t >>> 63;
            }
            trim();
        }

        /** |this| = |y| - |this|, |y| >= |this|: one pass, borrow propagated. */
        void rsubAbs(Big y) {
            resize(y.n);
            int[] x = d, yd = y.d;
            long borrow = 0;
            for (int i = 0; i < y.n; i++) {
                long t = (yd[i] & M) - (x[i] & M) - borrow;
                x[i] = (int) t;
                borrow = t >>> 63;
            }
            trim();
        }

        /**
         * this = this + y (yneg false) or this - y (yneg true), y >= 0: equal signs add the magnitudes, else the
         * smaller magnitude is subtracted from the larger, which gives its sign.
         */
        void addSigned(Big y, boolean yneg) {
            if (neg == yneg) {
                addAbs(y);
            } else if (cmpAbs(this, y) >= 0) {
                subAbs(y);
            } else {
                rsubAbs(y);
                neg = yneg;
            }
            if (n == 0) neg = false;
        }

        /** this = a * m, a >= 0, m >= 0: one pass, 64-bit carry. */
        void mulFrom(Big a, int m) {
            resize(a.n);
            int[] x = d, ad = a.d;
            long carry = 0;
            for (int i = 0; i < a.n; i++) {
                long p = (ad[i] & M) * m + carry;
                x[i] = (int) p;
                carry = p >>> 32;
            }
            if (carry != 0) push((int) carry);
            trim(); // m = 0
        }

        /** this = this * m, m >= 0: one pass, 64-bit carry; the sign stays. */
        void mulSmall(int m) {
            int[] x = d;
            long carry = 0;
            for (int i = 0; i < n; i++) {
                long p = (x[i] & M) * m + carry;
                x[i] = (int) p;
                carry = p >>> 32;
            }
            if (carry != 0) push((int) carry);
            trim(); // m = 0
        }

        /** this = this / m, this >= 0, m read as unsigned: one pass from the most significant limb. */
        void divSmall(int m) {
            int[] x = d;
            long mm = m & M, rem = 0;
            for (int i = n - 1; i >= 0; i--) {
                long cur = rem << 32 | (x[i] & M);
                x[i] = (int) Long.divideUnsigned(cur, mm);
                rem = Long.remainderUnsigned(cur, mm);
            }
            trim();
        }

        /**
         * this = this / b, this >= 0 and b > 0, truncated: 0 if this < b, divSmall if b has one limb, else Knuth's
         * algorithm D (TAOCP vol. 2, 4.3.1) in base 2^32 on copies of this and b shifted left until the top bit of b
         * is set, the quotient written into this array.
         */
        void div(Big b) {
            if (cmp(this, b) < 0) {
                n = 0;
                return;
            }
            if (b.n == 1) {
                divSmall(b.d[0]);
                return;
            }
            int m = n, bn = b.n;
            int[] a = d, v = b.d;
            int s = Integer.numberOfLeadingZeros(v[bn - 1]);
            // The long shift by 32 (s = 0) gives 0, where an int shift would take the count modulo 32.
            int[] vn = new int[bn];
            for (int i = bn - 1; i > 0; i--) vn[i] = v[i] << s | (int) ((v[i - 1] & M) >>> (32 - s));
            vn[0] = v[0] << s;
            int[] un = new int[m + 1];
            un[m] = (int) ((a[m - 1] & M) >>> (32 - s));
            for (int i = m - 1; i > 0; i--) un[i] = a[i] << s | (int) ((a[i - 1] & M) >>> (32 - s));
            un[0] = a[0] << s;
            n = m - bn + 1; // every quotient limb is written below
            long vtop = vn[bn - 1] & M, vnext = vn[bn - 2] & M;
            for (int j = m - bn; j >= 0; j--) {
                // Estimate from the two top limbs, corrected by the next limb of the divisor.
                long top = (un[j + bn] & M) << 32 | (un[j + bn - 1] & M);
                long qhat = Long.divideUnsigned(top, vtop), rhat = Long.remainderUnsigned(top, vtop);
                while ((qhat >>> 32) != 0
                        || Long.compareUnsigned(qhat * vnext, rhat << 32 | (un[j + bn - 2] & M)) > 0) {
                    qhat--;
                    rhat += vtop;
                    if ((rhat >>> 32) != 0) break;
                }
                // un[j..j+bn] -= qhat * vn
                long carry = 0, borrow = 0;
                for (int i = 0; i < bn; i++) {
                    long p = qhat * (vn[i] & M) + carry;
                    carry = p >>> 32;
                    long t = (un[j + i] & M) - (p & M) - borrow;
                    un[j + i] = (int) t;
                    borrow = t >>> 63;
                }
                long last = (un[j + bn] & M) - carry - borrow;
                un[j + bn] = (int) last;
                if ((last >>> 63) != 0) {
                    // qhat was one too large: add the divisor back.
                    qhat--;
                    carry = 0;
                    for (int i = 0; i < bn; i++) {
                        long sum = (un[j + i] & M) + (vn[i] & M) + carry;
                        un[j + i] = (int) sum;
                        carry = sum >>> 32;
                    }
                    un[j + bn] += (int) carry;
                }
                a[j] = (int) qhat;
            }
            trim();
        }
    }

    /** Magnitudes: number of limbs, then limbs from the most significant. */
    static int cmpAbs(Big a, Big b) {
        if (a.n != b.n) return a.n < b.n ? -1 : 1;
        for (int i = a.n - 1; i >= 0; i--) {
            if (a.d[i] != b.d[i]) return Integer.compareUnsigned(a.d[i], b.d[i]);
        }
        return 0;
    }

    /** Sign, then magnitudes. */
    static int cmp(Big a, Big b) {
        if (a.neg != b.neg) return a.neg ? -1 : 1;
        return a.neg ? cmpAbs(b, a) : cmpAbs(a, b);
    }

    public static void main(String[] args) throws IOException {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 27;
        BufferedOutputStream out = new BufferedOutputStream(new FileOutputStream(FileDescriptor.out));
        Big num = new Big(1), acc = new Big(0), den = new Big(1);
        Big t = new Big(0), d3 = new Big(0), d4 = new Big(0);
        int k = 0, i = 0;
        while (i < n) {
            k++;
            int k2 = 2 * k + 1;
            t.mulFrom(num, 2); // acc = (acc + 2 * num) * k2
            acc.addSigned(t, false);
            acc.mulSmall(k2);
            den.mulSmall(k2);
            num.mulSmall(k);
            if (cmp(num, acc) > 0) continue; // true too when acc < 0
            d3.mulFrom(num, 3); // d3 = (3 * num + acc) / den, acc >= num > 0 here
            d3.addAbs(acc);
            d3.div(den);
            d4.mulFrom(num, 4); // d4 = (4 * num + acc) / den
            d4.addAbs(acc);
            d4.div(den);
            if (cmp(d3, d4) != 0) continue;
            int digit = d3.n > 0 ? d3.d[0] : 0;
            out.write('0' + digit);
            i++;
            if (i % 10 == 0) out.write(("\t:" + i + "\n").getBytes(StandardCharsets.US_ASCII));
            t.mulFrom(den, digit); // acc = (acc - d3 * den) * 10
            acc.addSigned(t, true);
            acc.mulSmall(10);
            num.mulSmall(10);
        }
        if (i % 10 != 0) { // pad the last line to 10 characters
            out.write((" ".repeat(10 - i % 10) + "\t:" + i + "\n").getBytes(StandardCharsets.US_ASCII));
        }
        out.flush();
    }
}
