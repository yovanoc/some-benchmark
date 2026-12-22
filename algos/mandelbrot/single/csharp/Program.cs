// mandelbrot, langage pur, single (SPEC.md, annex A.8): an n x n bitmap of the Mandelbrot set,
// written as a binary PBM. Each pixel c = (x * inv - 1.5, y * inv - 1.0), inv = 2 / n, is iterated
// on its own in scalar 64-bit floating point, z = z^2 + c from z = 0, at most 50 times, with the
// escape test after each iteration; a pixel still inside sets its bit in the row (leftmost pixel in
// the most significant bit). One thread; each row goes through a BufferedStream (default size) as
// soon as it is computed. The JIT never fuses a multiply and an add on its own (SPEC.md §4.7).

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
                double zr = 0.0, zi = 0.0, tr = 0.0, ti = 0.0;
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
    }
}
