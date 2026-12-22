// bignums, opt (SPEC.md, §5.4 and annex A.1): the single program (java-single), plus family 1
// (standard threads, free split). The rounds run one after the other; inside a round, its four
// independent computations are taken one by one, longest first, from an atomic counter by
// min(BENCH_CPU, 4) threads (Thread, the calling one included), each with its own integers. No
// other family applies to Java: the limbs are already an int[] of primitives (families 3 and 6),
// and Java has neither inlining control (family 4) nor a standard arena (family 7).
// The computations, on multiprecision naturals, each converted to decimal text: 6000! (f = f * k for
// k = 2..6000), fib(100000) (a = a + b, then a and b swapped), sqrt(2) to 1000 decimals
// (s = 2 * 10^2000, x = 14 * 10^999, twelve Newton steps x = (x + s / x) / 2) and e to 1000
// decimals (term = 10^1010, e = term, then term = term / k and e = e + term for k = 1..459, and
// e = e / 10^10). The four run r times; the lines of the last round are printed, then the total
// length of the 4r decimal texts.
// The arithmetic is written here: 32-bit limbs in base 2^32, least significant first, no leading
// zero limb, in an int[] (unsigned, masked to long) that at least doubles when it lacks room;
// 64-bit intermediate products and carries; one-pass addition, and multiplication and division by
// a one-limb number; Knuth's algorithm D for the long division; decimal text by repeated division
// of a copy by 10^9.

import java.util.Arrays;
import java.util.concurrent.atomic.AtomicInteger;

public final class Bignums {
    static final long M = 0xFFFFFFFFL;

    /** A natural number: limbs d[0..n) least significant first, d[n - 1] != 0, n = 0 for zero. */
    static final class Big {
        int[] d;
        int n;

        Big(int[] d, int n) {
            this.d = d;
            this.n = n;
        }

        static Big small(int v) {
            Big x = new Big(new int[] {v}, 1);
            x.trim();
            return x;
        }

        Big copy() {
            return new Big(Arrays.copyOf(d, n), n);
        }

        void trim() {
            while (n > 0 && d[n - 1] == 0) n--;
        }

        /** Sets the length to len >= n, the new limbs zero; the array at least doubles when it lacks room. */
        void grow(int len) {
            if (len > d.length) d = Arrays.copyOf(d, Math.max(len, 2 * d.length));
            Arrays.fill(d, n, len, 0);
            n = len;
        }

        void push(int v) {
            grow(n + 1);
            d[n - 1] = v;
        }

        /** this = this + y: one pass, carry propagated. */
        void add(Big y) {
            if (n < y.n) grow(y.n);
            int[] x = d, v = y.d;
            int i = 0, yn = y.n, xn = n;
            long carry = 0;
            for (; i < yn; i++) {
                long s = (x[i] & M) + (v[i] & M) + carry;
                x[i] = (int) s;
                carry = s >>> 32;
            }
            for (; i < xn; i++) {
                long s = (x[i] & M) + carry;
                x[i] = (int) s;
                carry = s >>> 32;
            }
            if (carry != 0) push((int) carry);
        }

        /** this = this * m (m unsigned): one pass, 64-bit carry. */
        void mulSmall(int m) {
            int[] x = d;
            long mm = m & M, carry = 0;
            for (int i = 0; i < n; i++) {
                long p = (x[i] & M) * mm + carry;
                x[i] = (int) p;
                carry = p >>> 32;
            }
            if (carry != 0) push((int) carry);
            trim(); // m = 0
        }

        /** this = this / m, returns this % m (both unsigned): one pass from the most significant limb. */
        int divSmall(int m) {
            int[] x = d;
            long mm = m & M, rem = 0;
            for (int i = n - 1; i >= 0; i--) {
                long cur = rem << 32 | (x[i] & M);
                x[i] = (int) Long.divideUnsigned(cur, mm);
                rem = Long.remainderUnsigned(cur, mm);
            }
            trim();
            return (int) rem;
        }
    }

    /** Number of limbs, then limbs from the most significant. */
    static int cmp(Big a, Big b) {
        if (a.n != b.n) return a.n < b.n ? -1 : 1;
        for (int i = a.n - 1; i >= 0; i--)
            if (a.d[i] != b.d[i]) return Integer.compareUnsigned(a.d[i], b.d[i]);
        return 0;
    }

    /**
     * a / b, truncated: Knuth's algorithm D (TAOCP vol. 2, 4.3.1) in base 2^32, on copies of a and b
     * shifted left until the top bit of b is set; a one-limb divisor goes through divSmall.
     */
    static Big divide(Big a, Big b) {
        if (b.n == 1) {
            Big q = a.copy();
            q.divSmall(b.d[0]);
            return q;
        }
        if (cmp(a, b) < 0) return new Big(new int[0], 0);
        int m = a.n, n = b.n;
        int s = Integer.numberOfLeadingZeros(b.d[n - 1]);
        // The long shift gives 0 where an int shift by 32 (s = 0) would shift by 0.
        int[] vn = new int[n];
        for (int i = n - 1; i > 0; i--) vn[i] = b.d[i] << s | (int) ((b.d[i - 1] & M) >>> (32 - s));
        vn[0] = b.d[0] << s;
        int[] un = new int[m + 1];
        un[m] = (int) ((a.d[m - 1] & M) >>> (32 - s));
        for (int i = m - 1; i > 0; i--) un[i] = a.d[i] << s | (int) ((a.d[i - 1] & M) >>> (32 - s));
        un[0] = a.d[0] << s;
        Big q = new Big(new int[m - n + 1], m - n + 1);
        long vtop = vn[n - 1] & M, vnext = vn[n - 2] & M;
        for (int j = m - n; j >= 0; j--) {
            // Estimate from the two top limbs, corrected by the next limb of the divisor.
            long top = (un[j + n] & M) << 32 | (un[j + n - 1] & M);
            long qhat = Long.divideUnsigned(top, vtop), rhat = Long.remainderUnsigned(top, vtop);
            while ((qhat >>> 32) != 0 || Long.compareUnsigned(qhat * vnext, rhat << 32 | (un[j + n - 2] & M)) > 0) {
                qhat--;
                rhat += vtop;
                if ((rhat >>> 32) != 0) break;
            }
            // un[j..j+n] -= qhat * vn
            long carry = 0, borrow = 0;
            for (int i = 0; i < n; i++) {
                long p = qhat * (vn[i] & M) + carry;
                carry = p >>> 32;
                long t = (un[j + i] & M) - (p & M) - borrow;
                un[j + i] = (int) t;
                borrow = t >>> 63;
            }
            long t = (un[j + n] & M) - carry - borrow;
            un[j + n] = (int) t;
            if ((t >>> 63) != 0) {
                // qhat was one too large: add the divisor back.
                qhat--;
                carry = 0;
                for (int i = 0; i < n; i++) {
                    long sum = (un[j + i] & M) + (vn[i] & M) + carry;
                    un[j + i] = (int) sum;
                    carry = sum >>> 32;
                }
                un[j + n] += (int) carry;
            }
            q.d[j] = (int) qhat;
        }
        q.trim();
        return q;
    }

    /**
     * Decimal text: repeated division of a copy by 10^9, the chunks written from the last one, on 9
     * digits padded with zeros except the first.
     */
    static String text(Big x) {
        Big t = x.copy();
        int[] chunks = new int[x.n * 10 / 9 + 2]; // 32 n log10(2) / 9 + 1 at most
        int k = 0;
        while (t.n > 0) chunks[k++] = t.divSmall(1_000_000_000);
        StringBuilder s = new StringBuilder(9 * k + 1);
        s.append(k == 0 ? 0 : chunks[--k]);
        while (k > 0) {
            String c = Integer.toString(chunks[--k]);
            s.append("000000000", c.length(), 9).append(c);
        }
        return s.toString();
    }

    /** 10^n: 1 multiplied n times by 10. */
    static Big power10(int n) {
        Big x = Big.small(1);
        for (int i = 0; i < n; i++) x.mulSmall(10);
        return x;
    }

    static String decimals(String name, String t) {
        return name + ": " + t.charAt(0) + "." + t.substring(1, 11) + " ... " + t.substring(t.length() - 20);
    }

    /** The output line of a computation and the length of its decimal text. */
    record Line(String text, int digits) {}

    static Line factorial() {
        Big f = Big.small(1);
        for (int k = 2; k <= 6000; k++) f.mulSmall(k);
        String t = text(f);
        int sum = 0;
        for (int i = 0; i < t.length(); i++) sum += t.charAt(i) - '0';
        return new Line("6000!: " + t.length() + " digits, sum " + sum, t.length());
    }

    static Line fibonacci() {
        Big a = Big.small(0), b = Big.small(1);
        for (int k = 0; k < 100_000; k++) {
            a.add(b);
            Big c = a;
            a = b;
            b = c;
        }
        String t = text(a);
        return new Line("fib(100000): " + t.length() + " digits, last " + t.substring(t.length() - 20), t.length());
    }

    static Line sqrt2() {
        Big s = power10(2000);
        s.mulSmall(2);
        Big x = power10(999);
        x.mulSmall(14);
        for (int k = 0; k < 12; k++) {
            Big q = divide(s, x);
            x.add(q);
            x.divSmall(2);
        }
        String t = text(x);
        return new Line(decimals("sqrt(2)", t), t.length());
    }

    static Line euler() {
        Big term = power10(1010);
        Big e = term.copy();
        for (int k = 1; k <= 459; k++) {
            term.divSmall(k);
            e.add(term);
        }
        e = divide(e, power10(10));
        String t = text(e);
        return new Line(decimals("e", t), t.length());
    }

    /** The indices of the four computations of a round (their lines), longest first. */
    static final int[] ORDER = {1, 0, 2, 3};

    static Line compute(int index) {
        return switch (index) {
            case 0 -> factorial();
            case 1 -> fibonacci();
            case 2 -> sqrt2();
            default -> euler();
        };
    }

    /** One round: its four independent computations taken one by one from an atomic counter by `threads` threads, the calling one included. */
    static Line[] round(int threads) throws InterruptedException {
        Line[] lines = new Line[4];
        AtomicInteger next = new AtomicInteger();
        Runnable work = () -> {
            for (int i; (i = next.getAndIncrement()) < ORDER.length; ) lines[ORDER[i]] = compute(ORDER[i]);
        };
        Thread[] helpers = new Thread[threads - 1];
        for (int t = 0; t < helpers.length; t++) {
            helpers[t] = new Thread(work);
            helpers[t].start();
        }
        work.run();
        for (Thread h : helpers) h.join(); // join: the lines of the helpers are visible here
        return lines;
    }

    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
            // unset or not a number: the processors
        }
        return Runtime.getRuntime().availableProcessors();
    }

    public static void main(String[] args) throws InterruptedException {
        int r = args.length > 0 ? Integer.parseInt(args[0]) : 1;
        int threads = Math.min(threads(), ORDER.length);
        Line[] last = new Line[0];
        long digits = 0;
        for (int i = 0; i < r; i++) {
            last = round(threads);
            for (Line l : last) digits += l.digits();
        }
        StringBuilder out = new StringBuilder();
        for (Line l : last) out.append(l.text()).append('\n');
        out.append("digits: ").append(digits).append('\n');
        System.out.print(out);
        System.out.flush();
    }
}
