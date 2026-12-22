// spectral-norm, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// A(i, j) computed and divided for each element, one scalar sum per row.

using System.Globalization;

public static class Program
{
    static double A(int i, int j) => 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1);

    static void Av(double[] v, double[] output)
    {
        int n = v.Length;
        for (int i = 0; i < n; i++)
        {
            double s = 0;
            for (int j = 0; j < n; j++) s += A(i, j) * v[j];
            output[i] = s;
        }
    }

    static void Atv(double[] v, double[] output)
    {
        int n = v.Length;
        for (int i = 0; i < n; i++)
        {
            double s = 0;
            for (int j = 0; j < n; j++) s += A(j, i) * v[j];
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
        int n = args.Length > 0 ? int.Parse(args[0]) : 5500;
        double[] u = new double[n], v = new double[n], tmp = new double[n];
        Array.Fill(u, 1.0);
        for (int i = 0; i < 10; i++)
        {
            AtAv(u, v, tmp);
            AtAv(v, u, tmp);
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
