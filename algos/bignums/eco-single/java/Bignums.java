// bignums, eco-single (SPEC.md, annex A.1): four computations on java.math.BigInteger, the standard
// library of Java, each converted to decimal text by the library: 6000! (f = f * k for
// k = 2..6000), fib(100000) ((a, b) = (b, a + b)), sqrt(2) to 1000 decimals (s = 2 * 10^2000,
// x = 14 * 10^999, twelve Newton steps x = (x + s / x) / 2) and e to 1000 decimals
// (term = 10^1010, e = term, then term = term / k and e = e + term for k = 1..459, and
// e = e / 10^10). The four run r times on one thread; the lines of the last round are printed,
// then the total length of the 4r decimal texts.

import java.math.BigInteger;

public final class Bignums {
    static String decimals(String name, String t) {
        return name + ": " + t.charAt(0) + "." + t.substring(1, 11) + " ... " + t.substring(t.length() - 20);
    }

    /** The output line of a computation and the length of its decimal text. */
    record Line(String text, int digits) {}

    static Line factorial() {
        BigInteger f = BigInteger.ONE;
        for (int k = 2; k <= 6000; k++) f = f.multiply(BigInteger.valueOf(k));
        String t = f.toString();
        int sum = 0;
        for (int i = 0; i < t.length(); i++) sum += t.charAt(i) - '0';
        return new Line("6000!: " + t.length() + " digits, sum " + sum, t.length());
    }

    static Line fibonacci() {
        BigInteger a = BigInteger.ZERO, b = BigInteger.ONE;
        for (int k = 0; k < 100_000; k++) {
            BigInteger c = a.add(b);
            a = b;
            b = c;
        }
        String t = a.toString();
        return new Line("fib(100000): " + t.length() + " digits, last " + t.substring(t.length() - 20), t.length());
    }

    static Line sqrt2() {
        BigInteger s = BigInteger.TEN.pow(2000).multiply(BigInteger.TWO);
        BigInteger x = BigInteger.TEN.pow(999).multiply(BigInteger.valueOf(14));
        for (int k = 0; k < 12; k++) x = x.add(s.divide(x)).divide(BigInteger.TWO);
        String t = x.toString();
        return new Line(decimals("sqrt(2)", t), t.length());
    }

    static Line euler() {
        BigInteger term = BigInteger.TEN.pow(1010), e = term;
        for (int k = 1; k <= 459; k++) {
            term = term.divide(BigInteger.valueOf(k));
            e = e.add(term);
        }
        e = e.divide(BigInteger.TEN.pow(10));
        String t = e.toString();
        return new Line(decimals("e", t), t.length());
    }

    public static void main(String[] args) {
        int r = args.length > 0 ? Integer.parseInt(args[0]) : 1;
        Line[] last = new Line[0];
        long digits = 0;
        for (int i = 0; i < r; i++) {
            last = new Line[] {factorial(), fibonacci(), sqrt2(), euler()};
            for (Line l : last) digits += l.digits();
        }
        StringBuilder out = new StringBuilder();
        for (Line l : last) out.append(l.text()).append('\n');
        out.append("digits: ").append(digits).append('\n');
        System.out.print(out);
        System.out.flush();
    }
}
