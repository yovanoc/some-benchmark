// pidigits, optimized table (see SPEC.md, section 5.4): the program of the single-thread table, since no
// feature of the optimized table applies to this sequential computation; as there (see
// single/README.md): the spigot of Gibbons (num, acc, den), one term per step and one digit test
// with two divisions, with the multiprecision arithmetic written here: magnitudes in 32-bit limbs
// (base 2^32, least significant first) in a growable array plus a sign for acc, 64-bit
// intermediate products, schoolbook operations, Knuth's algorithm D for the long division.

public final class PiDigits {
    // A natural number: d[0..n) least significant limb first (unsigned), d[n-1] != 0, n = 0 for zero.
    static final class Big {
        int[] d = new int[4];
        int n;

        Big() {}

        Big(int v) {
            d[0] = v;
            n = 1;
            trim();
        }

        Big(Big y) {
            d = java.util.Arrays.copyOf(y.d, Math.max(y.n, 1));
            n = y.n;
        }

        // reserve keeps the limbs and grows the capacity to at least cap, twofold at least.
        void reserve(int cap) {
            if (cap > d.length) d = java.util.Arrays.copyOf(d, Math.max(cap, 2 * d.length));
        }

        void trim() {
            while (n > 0 && d[n - 1] == 0) n--;
        }

        void set(Big y) {
            reserve(y.n);
            System.arraycopy(y.d, 0, d, 0, y.n);
            n = y.n;
        }

        // this += y
        void add(Big y) {
            int m = Math.max(n, y.n);
            reserve(m + 1);
            long carry = 0;
            for (int i = 0; i < m; i++) {
                long s = carry + (i < n ? d[i] & M : 0) + (i < y.n ? y.d[i] & M : 0);
                d[i] = (int) s;
                carry = s >>> 32;
            }
            d[m] = (int) carry;
            n = m + 1;
            trim();
        }

        // this -= y, this >= y
        void sub(Big y) {
            long borrow = 0;
            for (int i = 0; i < n; i++) {
                long t = (d[i] & M) - (i < y.n ? y.d[i] & M : 0) - borrow;
                d[i] = (int) t;
                borrow = t >>> 63;
            }
            trim();
        }

        // this = y - this, y >= this
        void rsub(Big y) {
            reserve(y.n);
            long borrow = 0;
            for (int i = 0; i < y.n; i++) {
                long t = (y.d[i] & M) - (i < n ? d[i] & M : 0) - borrow;
                d[i] = (int) t;
                borrow = t >>> 63;
            }
            n = y.n;
            trim();
        }

        boolean neg; // sign, used by acc only

        // (this, neg) += (y, yneg): signed addition of magnitude and sign
        void addSigned(Big y, boolean yneg) {
            if (neg == yneg) add(y);
            else if (cmp(this, y) >= 0) sub(y);
            else {
                rsub(y);
                neg = yneg;
            }
            if (n == 0) neg = false;
        }
        // this = a * m (this may be a), m unsigned
        void mulSmall(Big a, int m) {
            int an = a.n;
            reserve(an + 1);
            long mm = m & M, carry = 0;
            for (int i = 0; i < an; i++) {
                long p = (a.d[i] & M) * mm + carry;
                d[i] = (int) p;
                carry = p >>> 32;
            }
            d[an] = (int) carry;
            n = an + 1;
            trim();
        }

        // this = this / m, returns this % m (unsigned)
        int divSmall(int m) {
            long mm = m & M, rem = 0;
            for (int i = n - 1; i >= 0; i--) {
                long cur = rem << 32 | (d[i] & M);
                d[i] = (int) Long.divideUnsigned(cur, mm);
                rem = Long.remainderUnsigned(cur, mm);
            }
            trim();
            return (int) rem;
        }

        // this = a / b (truncated), Knuth's algorithm D; this may be a, not b.
        void divide(Big a, Big b) {
            if (b.n == 1) {
                set(a);
                divSmall(b.d[0]);
                return;
            }
            if (cmp(a, b) < 0) {
                n = 0;
                return;
            }
            int m = a.n, bn = b.n;
            int s = Integer.numberOfLeadingZeros(b.d[bn - 1]);
            int[] vn = new int[bn], un = new int[m + 1];
            for (int i = bn - 1; i > 0; i--) vn[i] = b.d[i] << s | (int) ((b.d[i - 1] & M) >>> (32 - s));
            vn[0] = b.d[0] << s;
            un[m] = (int) ((a.d[m - 1] & M) >>> (32 - s));
            for (int i = m - 1; i > 0; i--) un[i] = a.d[i] << s | (int) ((a.d[i - 1] & M) >>> (32 - s));
            un[0] = a.d[0] << s;
            reserve(m - bn + 1);
            long vtop = vn[bn - 1] & M, vnext = vn[bn - 2] & M;
            for (int j = m - bn; j >= 0; j--) {
                long num = (un[j + bn] & M) << 32 | (un[j + bn - 1] & M);
                long qhat = Long.divideUnsigned(num, vtop), rhat = Long.remainderUnsigned(num, vtop);
                while ((qhat >>> 32) != 0 || Long.compareUnsigned(qhat * vnext, rhat << 32 | (un[j + bn - 2] & M)) > 0) {
                    qhat--;
                    rhat += vtop;
                    if ((rhat >>> 32) != 0) break;
                }
                long carry = 0, borrow = 0;
                for (int i = 0; i < bn; i++) {
                    long p = qhat * (vn[i] & M) + carry;
                    carry = p >>> 32;
                    long t = (un[i + j] & M) - (p & M) - borrow;
                    un[i + j] = (int) t;
                    borrow = t >>> 63;
                }
                long t = (un[j + bn] & M) - carry - borrow;
                un[j + bn] = (int) t;
                if ((t >>> 63) != 0) { // qhat was one too large: add the divisor back
                    qhat--;
                    carry = 0;
                    for (int i = 0; i < bn; i++) {
                        long u = (un[i + j] & M) + (vn[i] & M) + carry;
                        un[i + j] = (int) u;
                        carry = u >>> 32;
                    }
                    un[j + bn] += (int) carry;
                }
                d[j] = (int) qhat;
            }
            n = m - bn + 1;
            trim();
        }
    }

    static final long M = 0xFFFFFFFFL;

    static int cmp(Big a, Big b) {
        if (a.n != b.n) return a.n < b.n ? -1 : 1;
        for (int i = a.n - 1; i >= 0; i--)
            if (a.d[i] != b.d[i]) return Integer.compareUnsigned(a.d[i], b.d[i]);
        return 0;
    }

    public static void main(String[] args) {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 27;
        StringBuilder out = new StringBuilder();
        Big num = new Big(1), acc = new Big(0), den = new Big(1), d3 = new Big(), d4 = new Big(), t = new Big();
        char[] line = new char[10];
        int i = 0;
        for (int k = 1; i < n; k++) {
            int k2 = 2 * k + 1;
            t.mulSmall(num, 2); // acc = (acc + 2 num) * k2
            acc.addSigned(t, false);
            acc.mulSmall(acc, k2);
            den.mulSmall(den, k2); // den = den * k2
            num.mulSmall(num, k); // num = num * k
            if (acc.neg || cmp(num, acc) > 0) continue;
            d3.mulSmall(num, 3); // d3 = (3 num + acc) / den
            d3.add(acc);
            d3.divide(d3, den);
            d4.mulSmall(num, 4); // d4 = (4 num + acc) / den
            d4.add(acc);
            d4.divide(d4, den);
            if (cmp(d3, d4) != 0) continue;
            int digit = d3.n > 0 ? d3.d[0] : 0;
            line[i % 10] = (char) ('0' + digit);
            i++;
            if (i % 10 == 0) out.append(line).append("\t:").append(i).append('\n');
            t.mulSmall(den, digit); // acc = (acc - digit den) * 10
            acc.addSigned(t, true);
            acc.mulSmall(acc, 10);
            num.mulSmall(num, 10); // num = num * 10
        }
        if (i % 10 != 0) {
            for (int j = i % 10; j < 10; j++) line[j] = ' ';
            out.append(line).append("\t:").append(i).append('\n');
        }
        System.out.print(out);
        System.out.flush();
    }
}
