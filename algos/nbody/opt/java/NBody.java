// nbody, opt table (SPEC.md §5.4): the single program (java-single) with its bodies laid out as a
// structure of arrays (family 3, memory layout): one array of doubles per field, body i at index i,
// instead of an array of references to Body objects, since Java has no value types; it was 9 %
// faster than the array of objects (JOURNAL.md). Each step needs the one before and has only ten
// pairs, too little to share between threads (family 1).
//
// As in the single: five bodies (the Sun, Jupiter, Saturn, Uranus, Neptune), seven doubles each.
// The Sun gets the opposite of the total momentum, then n steps of 0.01: the pair loop i < j with
// one square root per pair updates the velocities, then every position moves. The energy is
// printed with 9 decimals before and after, rounded from its exact binary value (BigDecimal,
// SPEC.md §4.7). Every sum and product is grouped as in the annex.

import java.math.BigDecimal;
import java.math.RoundingMode;

public final class NBody {
    static final double PI = 3.141592653589793;
    static final double SOLAR_MASS = 4 * PI * PI;
    static final double DAYS_PER_YEAR = 365.24;

    // The bodies as a structure of arrays: one array of doubles per field, body i at index i.
    static final double[] x = new double[5], y = new double[5], z = new double[5];
    static final double[] vx = new double[5], vy = new double[5], vz = new double[5];
    static final double[] mass = new double[5];

    static void body(int i, double bx, double by, double bz, double bvx, double bvy, double bvz, double bmass) {
        x[i] = bx;
        y[i] = by;
        z[i] = bz;
        vx[i] = bvx;
        vy[i] = bvy;
        vz[i] = bvz;
        mass[i] = bmass;
    }

    static void planet(int i, double px, double py, double pz, double pvx, double pvy, double pvz, double pmass) {
        body(i, px, py, pz, pvx * DAYS_PER_YEAR, pvy * DAYS_PER_YEAR, pvz * DAYS_PER_YEAR, pmass * SOLAR_MASS);
    }

    static void advance(double dt) {
        for (int i = 0; i < 5; i++) {
            for (int j = i + 1; j < 5; j++) {
                double dx = x[i] - x[j];
                double dy = y[i] - y[j];
                double dz = z[i] - z[j];
                double d2 = (dx * dx + dy * dy) + dz * dz;
                double mag = dt / (d2 * Math.sqrt(d2));
                double mi = mass[i], mj = mass[j];
                vx[i] -= (dx * mj) * mag;
                vy[i] -= (dy * mj) * mag;
                vz[i] -= (dz * mj) * mag;
                vx[j] += (dx * mi) * mag;
                vy[j] += (dy * mi) * mag;
                vz[j] += (dz * mi) * mag;
            }
        }
        for (int i = 0; i < 5; i++) {
            x[i] += dt * vx[i];
            y[i] += dt * vy[i];
            z[i] += dt * vz[i];
        }
    }

    static double energy() {
        double e = 0;
        for (int i = 0; i < 5; i++) {
            e += (0.5 * mass[i]) * ((vx[i] * vx[i] + vy[i] * vy[i]) + vz[i] * vz[i]);
            for (int j = i + 1; j < 5; j++) {
                double dx = x[i] - x[j];
                double dy = y[i] - y[j];
                double dz = z[i] - z[j];
                e -= (mass[i] * mass[j]) / Math.sqrt((dx * dx + dy * dy) + dz * dz);
            }
        }
        return e;
    }

    // Formatter would round the text of Double.toString, a double rounding (SPEC.md §4.7).
    static String format(double e) {
        return new BigDecimal(e).setScale(9, RoundingMode.HALF_EVEN).toPlainString();
    }

    public static void main(String[] args) {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 1000;
        body(0, 0, 0, 0, 0, 0, 0, SOLAR_MASS);
        planet(1, 4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01, 1.66007664274403694e-03, 7.69901118419740425e-03, -6.90460016972063023e-05, 9.54791938424326609e-04);
        planet(2, 8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01, -2.76742510726862411e-03, 4.99852801234917238e-03, 2.30417297573763929e-05, 2.85885980666130812e-04);
        planet(3, 1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01, 2.96460137564761618e-03, 2.37847173959480950e-03, -2.96589568540237556e-05, 4.36624404335156298e-05);
        planet(4, 1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01, 2.68067772490389322e-03, 1.62824170038242295e-03, -9.51592254519715870e-05, 5.15138902046611451e-05);
        double px = 0, py = 0, pz = 0;
        for (int i = 0; i < 5; i++) {
            px += vx[i] * mass[i];
            py += vy[i] * mass[i];
            pz += vz[i] * mass[i];
        }
        vx[0] = -px / SOLAR_MASS;
        vy[0] = -py / SOLAR_MASS;
        vz[0] = -pz / SOLAR_MASS;
        System.out.print(format(energy()) + "\n");
        for (int i = 0; i < n; i++) advance(0.01);
        System.out.print(format(energy()) + "\n");
    }
}
