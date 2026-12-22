// bignums, optimized table (see SPEC.md, section 5.4): the single-thread algorithm, with the 4r
// computations (four per round, every round independent) taken one by one from an atomic counter by
// BENCH_CPU platform threads (Thread); the lines of the last round are printed. As in the
// single-thread table (see single/README.md): 6000!, fib(100000), sqrt(2) and e to 1000 decimals on
// multiprecision integers (Newton and a fixed-point series), each converted to decimal text, the
// whole repeated r times, with the multiprecision arithmetic written here: magnitudes in 32-bit
// limbs (base 2^32, least significant first) in a growable array, 64-bit intermediate products,
// schoolbook operations, Knuth's algorithm D for the long division, decimal text by repeated
// division by 10^9.

import java.util.concurrent.atomic.AtomicInteger;

public final class Bignums {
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

    // Decimal text of x, by repeated division of a copy by 10^9.
    static String text(Big x) {
        Big t = new Big(x);
        int[] chunks = new int[x.n * 10 / 9 + 2];
        int k = 0;
        while (t.n > 0) chunks[k++] = t.divSmall(1000000000);
        if (k == 0) return "0";
        StringBuilder sb = new StringBuilder(9 * k);
        sb.append(chunks[--k]);
        while (k > 0) {
            String c = Integer.toString(chunks[--k]);
            sb.append("000000000", c.length(), 9).append(c);
        }
        return sb.toString();
    }

    static Big power10(int e) {
        Big x = new Big(1);
        for (int i = 0; i < e; i++) x.mulSmall(x, 10);
        return x;
    }

    static String decimals(String name, String t) {
        return name + ": " + t.charAt(0) + "." + t.substring(1, 11) + " ... " + t.substring(t.length() - 20);
    }

    static String factorial() {
        Big f = new Big(1);
        for (int k = 2; k <= 6000; k++) f.mulSmall(f, k);
        String t = text(f);
        long sum = 0;
        for (int i = 0; i < t.length(); i++) sum += t.charAt(i) - '0';
        return "6000!: " + t.length() + " digits, sum " + sum;
    }

    static String fibonacci() {
        Big a = new Big(0), b = new Big(1);
        for (int k = 0; k < 100000; k++) { // (a, b) = (b, a + b)
            a.add(b);
            Big c = a;
            a = b;
            b = c;
        }
        String t = text(a);
        return "fib(100000): " + t.length() + " digits, last " + t.substring(t.length() - 20);
    }

    static String sqrt2() {
        Big s = power10(2000); // s = 2 * 10^2000
        s.mulSmall(s, 2);
        Big x = power10(999); // x = 14 * 10^999 (1.4)
        x.mulSmall(x, 14);
        Big q = new Big();
        for (int k = 0; k < 12; k++) { // x = (x + s / x) / 2
            q.divide(s, x);
            x.add(q);
            x.divSmall(2);
        }
        return decimals("sqrt(2)", text(x));
    }

    static String euler() {
        Big one = power10(1010); // fixed point: 1010 decimals
        Big term = new Big(one), e = new Big(one);
        for (int k = 1; k < 460; k++) { // term = term / k ; e = e + term
            term.divSmall(k);
            e.add(term);
        }
        e.divide(e, power10(10)); // keep 1000 decimals
        return decimals("e", text(e));
    }

    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
        }
        return Runtime.getRuntime().availableProcessors();
    }

    public static void main(String[] args) throws InterruptedException {
        int r = Math.max(1, args.length > 0 ? Integer.parseInt(args[0]) : 1);
        int tasks = 4 * r;
        String[] rounds = new String[tasks];
        AtomicInteger next = new AtomicInteger();
        Thread[] workers = new Thread[threads()];
        for (int w = 0; w < workers.length; w++) {
            workers[w] = new Thread(() -> {
                for (int j; (j = next.getAndIncrement()) < tasks;) {
                    rounds[j] = switch (j % 4) {
                        case 0 -> factorial();
                        case 1 -> fibonacci();
                        case 2 -> sqrt2();
                        default -> euler();
                    };
                }
            });
            workers[w].start();
        }
        for (Thread w : workers) w.join();
        StringBuilder out = new StringBuilder();
        for (int i = tasks - 4; i < tasks; i++) out.append(rounds[i]).append('\n');
        System.out.print(out);
        System.out.flush();
    }
}
