// mandelbrot, langage pur, multi (SPEC.md, annex A.8): the single algorithm (each pixel iterated on
// its own in scalar 64-bit floating point, at most 50 iterations, escape test after each one, 8
// pixels per byte) with the rows split into T = BENCH_CPU (default: the logical processors) static
// contiguous blocks: thread t (System.Threading.Thread, started once then joined) computes rows
// n*t/T to n*(t+1)/T - 1 straight into the image kept in memory, which the main thread then writes
// at once after the header. The JIT never fuses a multiply and an add on its own (SPEC.md §4.7).

using System.Text;

public static class Program
{
    const int Iterations = 50;

    // BENCH_CPU when it holds a positive integer, else the logical processors.
    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount;

    // Computes rows first to last-1 of the image.
    static void Rows(int n, int first, int last, byte[] image)
    {
        int rowBytes = (n + 7) / 8;
        double inv = 2.0 / n;
        for (int y = first; y < last; y++)
        {
            int row = y * rowBytes;
            double ci = y * inv - 1.0;
            for (int x = 0; x < n; x++)
            {
                double cr = x * inv - 1.5;
                double zr = 0.0, zi = 0.0, tr = 0.0, ti = 0.0;
                for (int i = 0; i < Iterations && tr + ti <= 4.0; i++)
                {
                    zi = 2.0 * zr * zi + ci;
                    zr = tr - ti + cr;
                    tr = zr * zr;
                    ti = zi * zi;
                }
                if (tr + ti <= 4.0) image[row + x / 8] |= (byte)(0x80 >> (x % 8));
            }
        }
    }

    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 200;
        int nt = Threads();
        byte[] image = new byte[n * ((n + 7) / 8)];
        var workers = new Thread[nt];
        for (int t = 0; t < nt; t++)
        {
            int first = (int)((long)n * t / nt), last = (int)((long)n * (t + 1) / nt);
            workers[t] = new Thread(() => Rows(n, first, last, image));
            workers[t].Start();
        }
        foreach (var w in workers) w.Join();
        using var output = Console.OpenStandardOutput();
        output.Write(Encoding.ASCII.GetBytes($"P4\n{n} {n}\n"));
        output.Write(image, 0, image.Length);
    }
}
