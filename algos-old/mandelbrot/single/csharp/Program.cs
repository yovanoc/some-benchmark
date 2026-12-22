// mandelbrot, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// each pixel iterated on its own in scalar 64-bit floating point, at most 50 iterations with an
// escape test after each one, 8 pixels packed per byte, each row written through a
// BufferedStream (default size).

using System.Text;

public static class Program
{
    const int Iterations = 50;

    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 200;
        int rowBytes = (n + 7) / 8;
        double inv = 2.0 / n;
        byte[] row = new byte[rowBytes];
        using var output = new BufferedStream(Console.OpenStandardOutput());
        output.Write(Encoding.ASCII.GetBytes($"P4\n{n} {n}\n"));
        for (int y = 0; y < n; y++)
        {
            double ci = y * inv - 1.0;
            Array.Clear(row);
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
                if (tr + ti <= 4.0) row[x / 8] |= (byte)(0x80 >> (x % 8));
            }
            output.Write(row, 0, rowBytes);
        }
        output.Flush();
    }
}
