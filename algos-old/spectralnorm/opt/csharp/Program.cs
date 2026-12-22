// spectral-norm, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table, each
// matrix-vector product split into BENCH_CPU blocks of contiguous rows, run by Parallel.For (at
// most BENCH_CPU threads of the .NET pool); the matrix element A(i, j) is inlined on request
// ([MethodImpl(MethodImplOptions.AggressiveInlining)], inlining control).

using System.Globalization;
using System.Runtime.CompilerServices;

public static class Program
{
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    static double A(int i, int j) => 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1);

    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount;

    static void Product(int nt, double[] v, double[] output, bool transposed)
    {
        int n = v.Length;
        Parallel.For(0, nt, new ParallelOptions { MaxDegreeOfParallelism = nt }, t =>
        {
            int from = (int)((long)n * t / nt), to = (int)((long)n * (t + 1) / nt);
            {
                for (int i = from; i < to; i++)
                {
                    double s = 0;
                    for (int j = 0; j < n; j++) s += (transposed ? A(j, i) : A(i, j)) * v[j];
                    output[i] = s;
                }
            }
        });
    }

    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 5500;
        int nt = Threads();
        double[] u = new double[n], v = new double[n], tmp = new double[n];
        Array.Fill(u, 1.0);
        for (int i = 0; i < 10; i++)
        {
            Product(nt, u, tmp, false);
            Product(nt, tmp, v, true);
            Product(nt, v, tmp, false);
            Product(nt, tmp, u, true);
        }
        double vbv = 0, vv = 0;
        for (int i = 0; i < n; i++)
        {
            vbv += u[i] * v[i];
            vv += v[i] * v[i];
        }
        Console.Out.Write(Math.Sqrt(vbv / vv).ToString("F9", CultureInfo.InvariantCulture) + "\n");
    }
}
