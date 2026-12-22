// nbody, opt table (SPEC.md §5.4, annex A.9): a copy of the single program, as §5.4 allows
// when no family gains 3 %; the trials and their measurements are in JOURNAL.md. Bodies as
// value types (struct Body, family 3) took 0.994 × the single's time on the bench machine,
// and a structure of arrays was within the noise (JOURNAL.md). Each step needs the one before
// and has only ten pairs, too little to share between threads (family 1); n is read at run
// time (family 2); nothing is boxed nor allocated in the loop (families 6 and 7). The single's
// description follows.
//
// nbody, single table (SPEC.md, annex A.9), on one thread. Five bodies (the Sun, Jupiter, Saturn,
// Uranus, Neptune), each an object of class Body with seven doubles, in an array. The Sun gets the
// opposite of the total momentum, then n steps of 0.01: the pair loop i < j with one square root
// per pair updates the velocities, then every position moves. The energy is printed with 9
// decimals before and after ("F9", rounded from the exact binary value since .NET Core 3.0). Every
// sum and product is grouped as in the annex.

using System.Globalization;

public static class Program
{
    const double PI = 3.141592653589793;
    const double SolarMass = 4 * PI * PI;
    const double DaysPerYear = 365.24;

    sealed class Body
    {
        public double X, Y, Z, Vx, Vy, Vz, Mass;
    }

    static Body Planet(double x, double y, double z, double vx, double vy, double vz, double mass) =>
        new Body { X = x, Y = y, Z = z, Vx = vx * DaysPerYear, Vy = vy * DaysPerYear, Vz = vz * DaysPerYear, Mass = mass * SolarMass };

    static void Advance(Body[] bodies, double dt)
    {
        for (int i = 0; i < 5; i++)
        {
            for (int j = i + 1; j < 5; j++)
            {
                double dx = bodies[i].X - bodies[j].X;
                double dy = bodies[i].Y - bodies[j].Y;
                double dz = bodies[i].Z - bodies[j].Z;
                double d2 = (dx * dx + dy * dy) + dz * dz;
                double mag = dt / (d2 * Math.Sqrt(d2));
                double mi = bodies[i].Mass, mj = bodies[j].Mass;
                bodies[i].Vx -= (dx * mj) * mag;
                bodies[i].Vy -= (dy * mj) * mag;
                bodies[i].Vz -= (dz * mj) * mag;
                bodies[j].Vx += (dx * mi) * mag;
                bodies[j].Vy += (dy * mi) * mag;
                bodies[j].Vz += (dz * mi) * mag;
            }
        }
        for (int i = 0; i < 5; i++)
        {
            bodies[i].X += dt * bodies[i].Vx;
            bodies[i].Y += dt * bodies[i].Vy;
            bodies[i].Z += dt * bodies[i].Vz;
        }
    }

    static double Energy(Body[] bodies)
    {
        double e = 0;
        for (int i = 0; i < 5; i++)
        {
            Body b = bodies[i];
            e += (0.5 * b.Mass) * ((b.Vx * b.Vx + b.Vy * b.Vy) + b.Vz * b.Vz);
            for (int j = i + 1; j < 5; j++)
            {
                double dx = b.X - bodies[j].X;
                double dy = b.Y - bodies[j].Y;
                double dz = b.Z - bodies[j].Z;
                e -= (b.Mass * bodies[j].Mass) / Math.Sqrt((dx * dx + dy * dy) + dz * dz);
            }
        }
        return e;
    }

    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0], CultureInfo.InvariantCulture) : 1000;
        Body[] bodies = {
            new Body { Mass = SolarMass },
            Planet(4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01, 1.66007664274403694e-03, 7.69901118419740425e-03, -6.90460016972063023e-05, 9.54791938424326609e-04),
            Planet(8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01, -2.76742510726862411e-03, 4.99852801234917238e-03, 2.30417297573763929e-05, 2.85885980666130812e-04),
            Planet(1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01, 2.96460137564761618e-03, 2.37847173959480950e-03, -2.96589568540237556e-05, 4.36624404335156298e-05),
            Planet(1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01, 2.68067772490389322e-03, 1.62824170038242295e-03, -9.51592254519715870e-05, 5.15138902046611451e-05),
        };
        double px = 0, py = 0, pz = 0;
        foreach (Body b in bodies)
        {
            px += b.Vx * b.Mass;
            py += b.Vy * b.Mass;
            pz += b.Vz * b.Mass;
        }
        bodies[0].Vx = -px / SolarMass;
        bodies[0].Vy = -py / SolarMass;
        bodies[0].Vz = -pz / SolarMass;
        Console.Out.Write(Energy(bodies).ToString("F9", CultureInfo.InvariantCulture) + "\n");
        for (int i = 0; i < n; i++) Advance(bodies, 0.01);
        Console.Out.Write(Energy(bodies).ToString("F9", CultureInfo.InvariantCulture) + "\n");
    }
}
