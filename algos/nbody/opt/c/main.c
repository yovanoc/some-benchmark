/* nbody, opt table (SPEC.md §5.4): a copy of the single program (c-single), as §5.4 allows when no
 * family gains 3 %; the trials and their measurements are in JOURNAL.md. Each step needs the one
 * before and has only ten pairs, too little to share between threads (family 1); the bodies are
 * already structs in an array, and a structure of arrays was 28 % slower in C (family 3); clang
 * already inlines advance, and its one array leaves restrict nothing to tell (families 4 and 5).
 *
 * As in the single: five bodies (the Sun, Jupiter, Saturn, Uranus, Neptune), each a struct of seven
 * doubles in an array. The Sun gets the opposite of the total momentum, then n steps of 0.01: the
 * pair loop i < j with one square root per pair updates the velocities, then every position moves.
 * The energy is printed with 9 decimals before and after. Every sum and product is grouped as in
 * the annex. */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#define PI 3.141592653589793
#define SOLAR_MASS (4 * PI * PI)
#define DAYS_PER_YEAR 365.24

typedef struct {
    double x, y, z, vx, vy, vz, mass;
} Body;

static Body planet(double x, double y, double z, double vx, double vy, double vz, double mass) {
    return (Body){x, y, z, vx * DAYS_PER_YEAR, vy * DAYS_PER_YEAR, vz * DAYS_PER_YEAR, mass * SOLAR_MASS};
}

static void advance(Body *bodies, double dt) {
    for (size_t i = 0; i < 5; i++) {
        for (size_t j = i + 1; j < 5; j++) {
            double dx = bodies[i].x - bodies[j].x;
            double dy = bodies[i].y - bodies[j].y;
            double dz = bodies[i].z - bodies[j].z;
            double d2 = (dx * dx + dy * dy) + dz * dz;
            double mag = dt / (d2 * sqrt(d2));
            double mi = bodies[i].mass, mj = bodies[j].mass;
            bodies[i].vx -= (dx * mj) * mag;
            bodies[i].vy -= (dy * mj) * mag;
            bodies[i].vz -= (dz * mj) * mag;
            bodies[j].vx += (dx * mi) * mag;
            bodies[j].vy += (dy * mi) * mag;
            bodies[j].vz += (dz * mi) * mag;
        }
    }
    for (size_t i = 0; i < 5; i++) {
        bodies[i].x += dt * bodies[i].vx;
        bodies[i].y += dt * bodies[i].vy;
        bodies[i].z += dt * bodies[i].vz;
    }
}

static double energy(const Body *bodies) {
    double e = 0;
    for (size_t i = 0; i < 5; i++) {
        const Body *b = &bodies[i];
        e += (0.5 * b->mass) * ((b->vx * b->vx + b->vy * b->vy) + b->vz * b->vz);
        for (size_t j = i + 1; j < 5; j++) {
            double dx = b->x - bodies[j].x;
            double dy = b->y - bodies[j].y;
            double dz = b->z - bodies[j].z;
            e -= (b->mass * bodies[j].mass) / sqrt((dx * dx + dy * dy) + dz * dz);
        }
    }
    return e;
}

int main(int argc, char **argv) {
    long n = argc > 1 ? atol(argv[1]) : 1000;
    Body bodies[5] = {
        {0, 0, 0, 0, 0, 0, SOLAR_MASS},
        planet(4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01, 1.66007664274403694e-03, 7.69901118419740425e-03, -6.90460016972063023e-05, 9.54791938424326609e-04),
        planet(8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01, -2.76742510726862411e-03, 4.99852801234917238e-03, 2.30417297573763929e-05, 2.85885980666130812e-04),
        planet(1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01, 2.96460137564761618e-03, 2.37847173959480950e-03, -2.96589568540237556e-05, 4.36624404335156298e-05),
        planet(1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01, 2.68067772490389322e-03, 1.62824170038242295e-03, -9.51592254519715870e-05, 5.15138902046611451e-05),
    };
    double px = 0, py = 0, pz = 0;
    for (size_t i = 0; i < 5; i++) {
        px += bodies[i].vx * bodies[i].mass;
        py += bodies[i].vy * bodies[i].mass;
        pz += bodies[i].vz * bodies[i].mass;
    }
    bodies[0].vx = -px / SOLAR_MASS;
    bodies[0].vy = -py / SOLAR_MASS;
    bodies[0].vz = -pz / SOLAR_MASS;
    printf("%.9f\n", energy(bodies));
    for (long i = 0; i < n; i++) advance(bodies, 0.01);
    printf("%.9f\n", energy(bodies));
    return 0;
}
