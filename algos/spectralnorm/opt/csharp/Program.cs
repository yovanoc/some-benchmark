// spectral-norm, opt table (SPEC.md §5.4, annex A.13): a copy of the multi program, as §5.4
// allows when no family gains 3 %; the trials and their measurements are in JOURNAL.md. With
// threads created once and a standard Barrier (family 1), and A(i, j) inlined on request
// (AggressiveInlining, family 4), the 40 matrix-vector products took 1.015 × the multi's time
// on the bench machine: about 120 thread creations for a second of computing (JOURNAL.md). The
// two together gained nothing; the vectors are already arrays of double (families 3 and
// 6). The multi's description follows.
//
// spectral-norm, multi table (SPEC.md, annex A.13): the single's algorithm (A(i, j) divided for each
// element, one scalar sum per row in the order j = 0 … n-1), with each of the 40 matrix-vector
// products split into T = BENCH_CPU blocks of contiguous rows [n*t/T, n*(t+1)/T), one
// System.Threading.Thread per block, started then joined for every product. The dot products and
// the output are computed on the main thread as in the single, so the result does not depend on T;
// it is printed with 9 decimals ("F9" rounds the exact binary value since .NET Core 3.0, SPEC.md
// §4.7).

using System.Globalization;

public static class Program
{
    // int, as C: (i+j)(i+j+1) overflows past n = 23170, far above the sizes of bench-sizes.txt.
    static double A(int i, int j) => 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1);

    // T: BENCH_CPU when it holds a positive integer, else the number of logical processors.
    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), NumberStyles.Integer, CultureInfo.InvariantCulture, out int t) && t > 0
            ? t
            : Environment.ProcessorCount;

    // The rows i in [from, to) of A·v, or of Aᵗ·v if transposed, into output.
    static void Rows(double[] v, double[] output, int from, int to, bool transposed)
    {
        for (int i = from; i < to; i++)
        {
            double s = 0.0;
            if (transposed)
            {
                for (int j = 0; j < v.Length; j++) s += A(j, i) * v[j];
            }
            else
            {
                for (int j = 0; j < v.Length; j++) s += A(i, j) * v[j];
            }
            output[i] = s;
        }
    }

    static void Product(int nt, double[] v, double[] output, bool transposed)
    {
        int n = v.Length;
        var workers = new Thread[nt];
        for (int t = 0; t < nt; t++)
        {
            int from = (int)((long)n * t / nt), to = (int)((long)n * (t + 1) / nt);
            workers[t] = new Thread(() => Rows(v, output, from, to, transposed));
            workers[t].Start();
        }
        foreach (var w in workers) w.Join();
    }

    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0], CultureInfo.InvariantCulture) : 5500;
        int nt = Threads();
        double[] u = new double[n], v = new double[n], tmp = new double[n];
        Array.Fill(u, 1.0);
        for (int r = 0; r < 10; r++)
        {
            Product(nt, u, tmp, false);
            Product(nt, tmp, v, true);
            Product(nt, v, tmp, false);
            Product(nt, tmp, u, true);
        }
        double vbv = 0.0, vv = 0.0;
        for (int i = 0; i < n; i++)
        {
            vbv += u[i] * v[i];
            vv += v[i] * v[i];
        }
        Console.Out.Write(Math.Sqrt(vbv / vv).ToString("F9", CultureInfo.InvariantCulture) + "\n");
    }
}
