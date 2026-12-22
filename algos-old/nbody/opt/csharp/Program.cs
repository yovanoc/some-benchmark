// n-body, optimized table (see SPEC.md, section 5.4): the program of the single-thread table, since no
// feature of the optimized table applies to this sequential computation; as there (see
// single/README.md): five bodies, each a record of seven 64-bit floats, advanced by the pair loop i
// < j with one square root per pair (no vectors, no approximate reciprocal square root).

using System.Globalization;

public static class Program
{
    const double PI = 3.141592653589793;
    const double SolarMass = 4 * PI * PI;
    const double DaysPerYear = 365.24;

    struct Body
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
                double d2 = dx * dx + dy * dy + dz * dz;
                double mag = dt / (d2 * Math.Sqrt(d2));
                bodies[i].Vx -= dx * bodies[j].Mass * mag;
                bodies[i].Vy -= dy * bodies[j].Mass * mag;
                bodies[i].Vz -= dz * bodies[j].Mass * mag;
                bodies[j].Vx += dx * bodies[i].Mass * mag;
                bodies[j].Vy += dy * bodies[i].Mass * mag;
                bodies[j].Vz += dz * bodies[i].Mass * mag;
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
            e += 0.5 * b.Mass * (b.Vx * b.Vx + b.Vy * b.Vy + b.Vz * b.Vz);
            for (int j = i + 1; j < 5; j++)
            {
                double dx = b.X - bodies[j].X;
                double dy = b.Y - bodies[j].Y;
                double dz = b.Z - bodies[j].Z;
                e -= b.Mass * bodies[j].Mass / Math.Sqrt(dx * dx + dy * dy + dz * dz);
            }
        }
        return e;
    }

    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 1000;
        Body[] bodies = {
            new Body { Mass = SolarMass },
            Planet(4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01, 1.66007664274403694e-03, 7.69901118419740425e-03, -6.90460016972063023e-05, 9.54791938424326609e-04),
            Planet(8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01, -2.76742510726862411e-03, 4.99852801234917238e-03, 2.30417297573763929e-05, 2.85885980666130812e-04),
            Planet(1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01, 2.96460137564761618e-03, 2.37847173959480950e-03, -2.96589568540237556e-05, 4.36624404335156298e-05),
            Planet(1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01, 2.68067772490389322e-03, 1.62824170038242295e-03, -9.51592254519715870e-05, 5.15138902046611451e-05),
        };
        double px = 0, py = 0, pz = 0;
        foreach (var b in bodies)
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
