// mandelbrot, multithreaded, the plain algorithm of the multi-thread table (see multi/README.md):
// the single-thread algorithm on BENCH_CPU blocks of contiguous rows, one System.Threading.Thread
// per block, the image kept in memory and written once all the threads are joined.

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
        var running = new Thread[nt];
        for (int t = 0; t < nt; t++)
        {
            int first = (int)((long)n * t / nt), last = (int)((long)n * (t + 1) / nt);
            running[t] = new Thread(() => Rows(n, first, last, image));
            running[t].Start();
        }
        foreach (var t in running) t.Join();
        using var output = Console.OpenStandardOutput();
        output.Write(Encoding.ASCII.GetBytes($"P4\n{n} {n}\n"));
        output.Write(image);
    }
}
