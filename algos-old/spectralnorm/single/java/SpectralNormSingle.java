// spectral-norm, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// A(i, j) computed and divided for each element, one scalar sum per row. The result is rounded
// to 9 decimals from its exact binary value (BigDecimal, half even), as printf of the C library.

import java.math.BigDecimal;
import java.math.RoundingMode;

public final class SpectralNormSingle {
    static double a(int i, int j) {
        return 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1);
    }

    static void av(double[] v, double[] out) {
        int n = v.length;
        for (int i = 0; i < n; i++) {
            double s = 0;
            for (int j = 0; j < n; j++) {
                s += a(i, j) * v[j];
            }
            out[i] = s;
        }
    }

    static void atv(double[] v, double[] out) {
        int n = v.length;
        for (int i = 0; i < n; i++) {
            double s = 0;
            for (int j = 0; j < n; j++) {
                s += a(j, i) * v[j];
            }
            out[i] = s;
        }
    }

    static void atav(double[] v, double[] out, double[] tmp) {
        av(v, tmp);
        atv(tmp, out);
    }

    public static void main(String[] args) {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 5500;
        double[] u = new double[n];
        double[] v = new double[n];
        double[] tmp = new double[n];
        java.util.Arrays.fill(u, 1.0);
        for (int i = 0; i < 10; i++) {
            atav(u, v, tmp);
            atav(v, u, tmp);
        }
        double vbv = 0, vv = 0;
        for (int i = 0; i < n; i++) {
            vbv += u[i] * v[i];
            vv += v[i] * v[i];
        }
        System.out.print(new BigDecimal(Math.sqrt(vbv / vv)).setScale(9, RoundingMode.HALF_EVEN).toPlainString() + "\n");
    }
}
