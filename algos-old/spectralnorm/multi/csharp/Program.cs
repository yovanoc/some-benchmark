// spectral-norm, multithreaded, the plain algorithm of the multi-thread table (see multi/README.md):
// the single-thread algorithm, each matrix-vector product split into BENCH_CPU blocks of
// contiguous rows, one System.Threading.Thread per block, started then joined for every product.

using System.Globalization;

public static class Program
{
    static double A(int i, int j) => 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1);

    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount;

    static void Product(int nt, double[] v, double[] output, bool transposed)
    {
        int n = v.Length;
        var running = new Thread[nt];
        for (int t = 0; t < nt; t++)
        {
            int from = (int)((long)n * t / nt), to = (int)((long)n * (t + 1) / nt);
            running[t] = new Thread(() =>
            {
                for (int i = from; i < to; i++)
                {
                    double s = 0;
                    for (int j = 0; j < n; j++) s += (transposed ? A(j, i) : A(i, j)) * v[j];
                    output[i] = s;
                }
            });
            running[t].Start();
        }
        foreach (var t in running) t.Join();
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
