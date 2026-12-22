// spectral-norm, single table (SPEC.md, annex A.13), one thread: 10 rounds of v = AᵗA·u, u = AᵗA·v,
// with A(i, j) = 1 / ((i+j)(i+j+1)/2 + i + 1), the denominator computed in integers then divided
// for each element (no cached matrix, no approximate reciprocal), and one scalar sum per row in the
// order j = 0 … n-1; then sqrt(u·v / v·v), each dot product a single sum in index order, printed
// with 9 decimals ("F9" rounds the exact binary value since .NET Core 3.0, SPEC.md §4.7).

using System.Globalization;

public static class Program
{
    // int, as C: (i+j)(i+j+1) overflows past n = 23170, far above the sizes of bench-sizes.txt.
    static double A(int i, int j) => 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1);

    static void Av(double[] v, double[] output)
    {
        for (int i = 0; i < output.Length; i++)
        {
            double s = 0.0;
            for (int j = 0; j < v.Length; j++) s += A(i, j) * v[j];
            output[i] = s;
        }
    }

    static void Atv(double[] v, double[] output)
    {
        for (int i = 0; i < output.Length; i++)
        {
            double s = 0.0;
            for (int j = 0; j < v.Length; j++) s += A(j, i) * v[j];
            output[i] = s;
        }
    }

    static void AtAv(double[] v, double[] output, double[] tmp)
    {
        Av(v, tmp);
        Atv(tmp, output);
    }

    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0], CultureInfo.InvariantCulture) : 5500;
        double[] u = new double[n], v = new double[n], tmp = new double[n];
        Array.Fill(u, 1.0);
        for (int r = 0; r < 10; r++)
        {
            AtAv(u, v, tmp);
            AtAv(v, u, tmp);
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
