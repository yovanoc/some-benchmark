// pidigits, eco-single (SPEC.md, annex A.10): Gibbons' spigot on java.math.BigInteger, the
// multiprecision integers of Java's standard library, whose multiplication by a long is not public:
// each multiplication by a small integer takes a BigInteger built from it (BigInteger.valueOf).
// For each term k: acc = (acc + 2 * num) * (2k + 1), den = den * (2k + 1), num = num * k; when
// num <= acc, d3 = (3 * num + acc) / den and d4 = (4 * num + acc) / den, truncated; when they agree,
// d3 is the next digit, printed (10 a line, then a tab and the count) and taken out:
// acc = (acc - d3 * den) * 10, num = num * 10.

import java.io.BufferedOutputStream;
import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;

public final class PiDigits {
    public static void main(String[] args) throws IOException {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 27;
        BufferedOutputStream out = new BufferedOutputStream(new FileOutputStream(FileDescriptor.out));
        BigInteger num = BigInteger.ONE, acc = BigInteger.ZERO, den = BigInteger.ONE;
        long k = 0;
        int i = 0;
        while (i < n) {
            k++;
            BigInteger k2 = BigInteger.valueOf(2 * k + 1);
            acc = acc.add(num.multiply(BigInteger.TWO)).multiply(k2);
            den = den.multiply(k2);
            num = num.multiply(BigInteger.valueOf(k));
            if (num.compareTo(acc) > 0) continue;
            BigInteger d3 = num.multiply(BigInteger.valueOf(3)).add(acc).divide(den);
            BigInteger d4 = num.multiply(BigInteger.valueOf(4)).add(acc).divide(den);
            if (!d3.equals(d4)) continue;
            out.write('0' + d3.intValue());
            i++;
            if (i % 10 == 0) out.write(("\t:" + i + "\n").getBytes(StandardCharsets.US_ASCII));
            acc = acc.subtract(den.multiply(d3)).multiply(BigInteger.TEN);
            num = num.multiply(BigInteger.TEN);
        }
        if (i % 10 != 0) { // pad the last line to 10 characters
            out.write((" ".repeat(10 - i % 10) + "\t:" + i + "\n").getBytes(StandardCharsets.US_ASCII));
        }
        out.flush();
    }
}
