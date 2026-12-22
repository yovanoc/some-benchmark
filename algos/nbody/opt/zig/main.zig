// nbody, opt table (SPEC.md §5.4): a copy of the single program (zig-single), as §5.4 allows when
// no family gains 3 %; the trials and their measurements are in JOURNAL.md. Each step needs the
// one before and has only ten pairs, too little to share between threads (family 1); the bodies are
// already structs in an array, and a structure of arrays was 2.1 times slower in Zig (family 3);
// advance is already inlined, and its one array leaves noalias nothing to tell (families 4 and 5);
// the constants are already comptime (family 2).
//
// As in the single: five bodies (the Sun, Jupiter, Saturn, Uranus, Neptune), each a struct of
// seven f64 in an array. The Sun gets the opposite of the total momentum, then n steps of 0.01: the
// pair loop i < j with one square root per pair updates the velocities, then every position moves.
// The energy is printed with 9 decimals before and after. Every sum and product is grouped as in
// the annex.

const std = @import("std");

const PI = 3.141592653589793;
const SOLAR_MASS = 4.0 * PI * PI;
const DAYS_PER_YEAR = 365.24;

const Body = struct { x: f64, y: f64, z: f64, vx: f64, vy: f64, vz: f64, mass: f64 };

fn planet(x: f64, y: f64, z: f64, vx: f64, vy: f64, vz: f64, mass: f64) Body {
    return .{ .x = x, .y = y, .z = z, .vx = vx * DAYS_PER_YEAR, .vy = vy * DAYS_PER_YEAR, .vz = vz * DAYS_PER_YEAR, .mass = mass * SOLAR_MASS };
}

fn advance(bodies: *[5]Body, dt: f64) void {
    for (0..5) |i| {
        for (i + 1..5) |j| {
            const dx = bodies[i].x - bodies[j].x;
            const dy = bodies[i].y - bodies[j].y;
            const dz = bodies[i].z - bodies[j].z;
            const d2 = (dx * dx + dy * dy) + dz * dz;
            const mag = dt / (d2 * @sqrt(d2));
            const mi = bodies[i].mass;
            const mj = bodies[j].mass;
            bodies[i].vx -= (dx * mj) * mag;
            bodies[i].vy -= (dy * mj) * mag;
            bodies[i].vz -= (dz * mj) * mag;
            bodies[j].vx += (dx * mi) * mag;
            bodies[j].vy += (dy * mi) * mag;
            bodies[j].vz += (dz * mi) * mag;
        }
    }
    for (bodies) |*b| {
        b.x += dt * b.vx;
        b.y += dt * b.vy;
        b.z += dt * b.vz;
    }
}

fn energy(bodies: *const [5]Body) f64 {
    var e: f64 = 0;
    for (bodies, 0..) |b, i| {
        e += (0.5 * b.mass) * ((b.vx * b.vx + b.vy * b.vy) + b.vz * b.vz);
        for (i + 1..5) |j| {
            const dx = b.x - bodies[j].x;
            const dy = b.y - bodies[j].y;
            const dz = b.z - bodies[j].z;
            e -= (b.mass * bodies[j].mass) / @sqrt((dx * dx + dy * dy) + dz * dz);
        }
    }
    return e;
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: usize = if (args.len > 1) try std.fmt.parseInt(usize, args[1], 10) else 1000;
    var bodies = [5]Body{
        .{ .x = 0, .y = 0, .z = 0, .vx = 0, .vy = 0, .vz = 0, .mass = SOLAR_MASS },
        planet(4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01, 1.66007664274403694e-03, 7.69901118419740425e-03, -6.90460016972063023e-05, 9.54791938424326609e-04),
        planet(8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01, -2.76742510726862411e-03, 4.99852801234917238e-03, 2.30417297573763929e-05, 2.85885980666130812e-04),
        planet(1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01, 2.96460137564761618e-03, 2.37847173959480950e-03, -2.96589568540237556e-05, 4.36624404335156298e-05),
        planet(1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01, 2.68067772490389322e-03, 1.62824170038242295e-03, -9.51592254519715870e-05, 5.15138902046611451e-05),
    };
    var px: f64 = 0;
    var py: f64 = 0;
    var pz: f64 = 0;
    for (bodies) |b| {
        px += b.vx * b.mass;
        py += b.vy * b.mass;
        pz += b.vz * b.mass;
    }
    bodies[0].vx = -px / SOLAR_MASS;
    bodies[0].vy = -py / SOLAR_MASS;
    bodies[0].vz = -pz / SOLAR_MASS;
    // printf of the C library: Zig's {d:.9} rounds its shortest digits half up, not the exact value
    // (SPEC.md §4.7); 0.1234567895 would print 0.123456790 instead of 0.123456789.
    _ = std.c.printf("%.9f\n", energy(&bodies));
    for (0..n) |_| advance(&bodies, 0.01);
    _ = std.c.printf("%.9f\n", energy(&bodies));
}
