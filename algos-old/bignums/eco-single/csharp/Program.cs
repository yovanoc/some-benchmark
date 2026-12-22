// bignums, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// 6000!, fib(100000), sqrt(2) and e to 1000 decimals on multiprecision integers (Newton and a
// fixed-point series), each converted to decimal text, the whole repeated r times, with the
// multiprecision integers of the standard library (System.Numerics.BigInteger).

using System.Numerics;
using System.Text;

public static class Program
{
    static string Decimals(string name, string t) => $"{name}: {t[0]}.{t.Substring(1, 10)} ... {t.Substring(t.Length - 20)}";

    static string Factorial()
    {
        BigInteger f = BigInteger.One;
        for (long k = 2; k <= 6000; k++) f *= k;
        string t = f.ToString();
        long sum = 0;
        foreach (char c in t) sum += c - '0';
        return $"6000!: {t.Length} digits, sum {sum}";
    }

    static string Fibonacci()
    {
        BigInteger a = BigInteger.Zero, b = BigInteger.One;
        for (int k = 0; k < 100000; k++)
        {
            BigInteger c = a + b;
            a = b;
            b = c;
        }
        string t = a.ToString();
        return $"fib(100000): {t.Length} digits, last {t.Substring(t.Length - 20)}";
    }

    static string Sqrt2()
    {
        BigInteger s = BigInteger.Pow(10, 2000) * 2;
        BigInteger x = BigInteger.Pow(10, 999) * 14;
        for (int k = 0; k < 12; k++) x = (x + s / x) / 2;
        return Decimals("sqrt(2)", x.ToString());
    }

    static string Euler()
    {
        BigInteger term = BigInteger.Pow(10, 1010), e = term;
        for (long k = 1; k < 460; k++)
        {
            term /= k;
            e += term;
        }
        e /= BigInteger.Pow(10, 10);
        return Decimals("e", e.ToString());
    }

    public static void Main(string[] args)
    {
        int r = args.Length > 0 ? int.Parse(args[0]) : 1;
        string[] lines = Array.Empty<string>();
        for (int i = 0; i < r; i++) lines = new[] { Factorial(), Fibonacci(), Sqrt2(), Euler() };
        var output = new StringBuilder();
        foreach (var l in lines) output.Append(l).Append('\n');
        Console.Out.Write(output.ToString());
    }
}
