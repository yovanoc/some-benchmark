// mandelbrot, optimized table (see SPEC.md, section 5.4), the multi-thread algorithm: the single-thread
// algorithm on blocks of contiguous rows (64 per thread) taken dynamically by Parallel.For (at most
// BENCH_CPU threads), the image kept in memory and written once all the threads are joined.

using System.Text;

public static class Program
{
    const int Iterations = 50;

    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount;

    static void Rows(int n, int first, int last, byte[] image)
    {
        int rowBytes = (n + 7) / 8;
        double inv = 2.0 / n;
        for (int y = first; y < last; y++)
        {
            double ci = y * inv - 1.0;
            for (int x = 0; x < n; x++)
            {
                double cr = x * inv - 1.5;
                double zr = 0, zi = 0, tr = 0, ti = 0;
                for (int i = 0; i < Iterations && tr + ti <= 4.0; i++)
                {
                    zi = 2.0 * zr * zi + ci;
                    zr = tr - ti + cr;
                    tr = zr * zr;
                    ti = zi * zi;
                }
                if (tr + ti <= 4.0) image[y * rowBytes + x / 8] |= (byte)(0x80 >> (x % 8));
            }
        }
    }

    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 200;
        int nt = Threads();
        byte[] image = new byte[(n + 7) / 8 * n];
        int blocks = 64 * nt;
        Parallel.For(0, blocks, new ParallelOptions { MaxDegreeOfParallelism = nt },
            b => Rows(n, (int)((long)n * b / blocks), (int)((long)n * (b + 1) / blocks), image));
        using var output = Console.OpenStandardOutput();
        output.Write(Encoding.ASCII.GetBytes($"P4\n{n} {n}\n"));
        output.Write(image);
    }
}
