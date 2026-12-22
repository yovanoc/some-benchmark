// mandelbrot, langage pur, opt (SPEC.md, annex A.8 and §5.4): the single algorithm (each pixel
// iterated on its own in scalar 64-bit floating point, at most 50 iterations, escape test after
// each one, 8 pixels per byte) on standard threads with a dynamic split (§5.4, family 1): the
// image, kept in memory, is cut into 64 * T blocks of contiguous rows, and T = BENCH_CPU threads
// (default: the logical processors; System.Threading.Thread, started once then joined) take them
// one at a time from a counter (Interlocked.Increment), so the heavy rows across the middle of the
// set are shared out instead of falling to the middle blocks of the multi's static split. The main
// thread then writes the image row by row through a BufferedStream (default size), as the single
// does. No other family applies: no data structure but the image, Rows is called once per block
// (nothing to gain from AggressiveInlining), no boxing, no allocation in the loop. The JIT never
// fuses a multiply and an add on its own (SPEC.md §4.7).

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
        int rowBytes = (n + 7) / 8;
        byte[] image = new byte[n * rowBytes];
        int blocks = 64 * nt;
        int next = 0;
        var workers = new Thread[nt];
        for (int t = 0; t < nt; t++)
        {
            workers[t] = new Thread(() =>
            {
                while (true)
                {
                    int b = Interlocked.Increment(ref next) - 1;
                    if (b >= blocks) break;
                    Rows(n, (int)((long)n * b / blocks), (int)((long)n * (b + 1) / blocks), image);
                }
            });
            workers[t].Start();
        }
        foreach (var w in workers) w.Join();
        using var output = new BufferedStream(Console.OpenStandardOutput());
        output.Write(Encoding.ASCII.GetBytes($"P4\n{n} {n}\n"));
        for (int y = 0; y < n; y++) output.Write(image, y * rowBytes, rowBytes);
    }
}
