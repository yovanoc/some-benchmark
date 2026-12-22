// nbody, single table (SPEC.md, annex A.9), on one thread. Five bodies (the Sun, Jupiter, Saturn,
// Uranus, Neptune), each an object of class Body with seven doubles, in an array. The Sun gets the
// opposite of the total momentum, then n steps of 0.01: the pair loop i < j with one square root
// per pair updates the velocities, then every position moves. The energy is printed with 9
// decimals before and after, rounded from its exact binary value (BigDecimal, SPEC.md §4.7). Every
// sum and product is grouped as in the annex.

import java.math.BigDecimal;
import java.math.RoundingMode;

public final class NBody {
    static final double PI = 3.141592653589793;
    static final double SOLAR_MASS = 4 * PI * PI;
    static final double DAYS_PER_YEAR = 365.24;

    static final class Body {
        double x, y, z, vx, vy, vz, mass;

        Body(double x, double y, double z, double vx, double vy, double vz, double mass) {
            this.x = x;
            this.y = y;
            this.z = z;
            this.vx = vx;
            this.vy = vy;
            this.vz = vz;
            this.mass = mass;
        }
    }

    static Body planet(double x, double y, double z, double vx, double vy, double vz, double mass) {
        return new Body(x, y, z, vx * DAYS_PER_YEAR, vy * DAYS_PER_YEAR, vz * DAYS_PER_YEAR, mass * SOLAR_MASS);
    }

    static void advance(Body[] bodies, double dt) {
        for (int i = 0; i < 5; i++) {
            Body bi = bodies[i];
            for (int j = i + 1; j < 5; j++) {
                Body bj = bodies[j];
                double dx = bi.x - bj.x;
                double dy = bi.y - bj.y;
                double dz = bi.z - bj.z;
                double d2 = (dx * dx + dy * dy) + dz * dz;
                double mag = dt / (d2 * Math.sqrt(d2));
                double mi = bi.mass, mj = bj.mass;
                bi.vx -= (dx * mj) * mag;
                bi.vy -= (dy * mj) * mag;
                bi.vz -= (dz * mj) * mag;
                bj.vx += (dx * mi) * mag;
                bj.vy += (dy * mi) * mag;
                bj.vz += (dz * mi) * mag;
            }
        }
        for (Body b : bodies) {
            b.x += dt * b.vx;
            b.y += dt * b.vy;
            b.z += dt * b.vz;
        }
    }

    static double energy(Body[] bodies) {
        double e = 0;
        for (int i = 0; i < 5; i++) {
            Body b = bodies[i];
            e += (0.5 * b.mass) * ((b.vx * b.vx + b.vy * b.vy) + b.vz * b.vz);
            for (int j = i + 1; j < 5; j++) {
                double dx = b.x - bodies[j].x;
                double dy = b.y - bodies[j].y;
                double dz = b.z - bodies[j].z;
                e -= (b.mass * bodies[j].mass) / Math.sqrt((dx * dx + dy * dy) + dz * dz);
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
        Body[] bodies = {
            new Body(0, 0, 0, 0, 0, 0, SOLAR_MASS),
            planet(4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01, 1.66007664274403694e-03, 7.69901118419740425e-03, -6.90460016972063023e-05, 9.54791938424326609e-04),
            planet(8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01, -2.76742510726862411e-03, 4.99852801234917238e-03, 2.30417297573763929e-05, 2.85885980666130812e-04),
            planet(1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01, 2.96460137564761618e-03, 2.37847173959480950e-03, -2.96589568540237556e-05, 4.36624404335156298e-05),
            planet(1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01, 2.68067772490389322e-03, 1.62824170038242295e-03, -9.51592254519715870e-05, 5.15138902046611451e-05),
        };
        double px = 0, py = 0, pz = 0;
        for (Body b : bodies) {
            px += b.vx * b.mass;
            py += b.vy * b.mass;
            pz += b.vz * b.mass;
        }
        bodies[0].vx = -px / SOLAR_MASS;
        bodies[0].vy = -py / SOLAR_MASS;
        bodies[0].vz = -pz / SOLAR_MASS;
        System.out.print(format(energy(bodies)) + "\n");
        for (int i = 0; i < n; i++) advance(bodies, 0.01);
        System.out.print(format(energy(bodies)) + "\n");
    }
}
