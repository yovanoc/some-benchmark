// spectral-norm, single table (SPEC.md, annex A.13), one thread: 10 rounds of v = AᵗA·u, u = AᵗA·v,
// with A(i, j) = 1 / ((i+j)(i+j+1)/2 + i + 1), the denominator computed in integers then divided
// for each element (no cached matrix, no approximate reciprocal), and one scalar sum per row in the
// order j = 0 … n-1; then sqrt(u·v / v·v), each dot product a single sum in index order, printed
// with 9 decimals rounded from its exact binary value (BigDecimal, SPEC.md §4.7).

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.Arrays;

public final class SpectralNorm {
    // int, as C: (i+j)(i+j+1) overflows past n = 23170, far above the sizes of bench-sizes.txt.
    static double a(int i, int j) {
        return 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1);
    }

    static void av(double[] v, double[] out) {
        for (int i = 0; i < out.length; i++) {
            double s = 0.0;
            for (int j = 0; j < v.length; j++) s += a(i, j) * v[j];
            out[i] = s;
        }
    }

    static void atv(double[] v, double[] out) {
        for (int i = 0; i < out.length; i++) {
            double s = 0.0;
            for (int j = 0; j < v.length; j++) s += a(j, i) * v[j];
            out[i] = s;
        }
    }

    static void atav(double[] v, double[] out, double[] tmp) {
        av(v, tmp);
        atv(tmp, out);
    }

    public static void main(String[] args) {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 5500;
        double[] u = new double[n], v = new double[n], tmp = new double[n];
        Arrays.fill(u, 1.0);
        for (int r = 0; r < 10; r++) {
            atav(u, v, tmp);
            atav(v, u, tmp);
        }
        double vbv = 0.0, vv = 0.0;
        for (int i = 0; i < n; i++) {
            vbv += u[i] * v[i];
            vv += v[i] * v[i];
        }
        // Formatter would round the text of Double.toString, a double rounding (SPEC.md §4.7).
        System.out.print(new BigDecimal(Math.sqrt(vbv / vv)).setScale(9, RoundingMode.HALF_EVEN).toPlainString() + "\n");
    }
}
