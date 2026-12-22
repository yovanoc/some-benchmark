// pidigits, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// the spigot of Gibbons (num, acc, den), one term per step and one digit test with two
// divisions, with the multiprecision integers of the standard library (java.math.BigInteger).

import java.math.BigInteger;

public final class PiDigitsSingle {
    public static void main(String[] args) {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 27;
        StringBuilder out = new StringBuilder();
        BigInteger num = BigInteger.ONE, acc = BigInteger.ZERO, den = BigInteger.ONE;
        char[] line = new char[10];
        int i = 0;
        for (long k = 1; i < n; k++) {
            BigInteger k2 = BigInteger.valueOf(2 * k + 1);
            acc = acc.add(num.multiply(BigInteger.TWO)).multiply(k2);
            den = den.multiply(k2);
            num = num.multiply(BigInteger.valueOf(k));
            if (num.compareTo(acc) > 0) continue;
            BigInteger d3 = num.multiply(BigInteger.valueOf(3)).add(acc).divide(den);
            BigInteger d4 = num.multiply(BigInteger.valueOf(4)).add(acc).divide(den);
            if (d3.compareTo(d4) != 0) continue;
            int digit = d3.intValue();
            line[i % 10] = (char) ('0' + digit);
            i++;
            if (i % 10 == 0) out.append(line).append("\t:").append(i).append('\n');
            acc = acc.subtract(den.multiply(BigInteger.valueOf(digit))).multiply(BigInteger.TEN);
            num = num.multiply(BigInteger.TEN);
        }
        if (i % 10 != 0) {
            for (int j = i % 10; j < 10; j++) line[j] = ' ';
            out.append(line).append("\t:").append(i).append('\n');
        }
        System.out.print(out);
        System.out.flush();
    }
}
