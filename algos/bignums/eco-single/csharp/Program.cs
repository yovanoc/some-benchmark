// bignums, eco-single (SPEC.md, annex A.1): four computations on System.Numerics.BigInteger, the
// standard library of .NET, each converted to decimal text by the library: 6000! (f = f * k for
// k = 2..6000), fib(100000) ((a, b) = (b, a + b)), sqrt(2) to 1000 decimals (s = 2 * 10^2000,
// x = 14 * 10^999, twelve Newton steps x = (x + s / x) / 2) and e to 1000 decimals
// (term = 10^1010, e = term, then term = term / k and e = e + term for k = 1..459, and
// e = e / 10^10). The four run r times on one thread; the lines of the last round are printed,
// then the total length of the 4r decimal texts.
// Not verified: written without the C# toolchain (dotnet is not installed here).

using System.Numerics;
using System.Text;

public static class Program
{
    static string Decimals(string name, string t) =>
        name + ": " + t.Substring(0, 1) + "." + t.Substring(1, 10) + " ... " + t.Substring(t.Length - 20);

    // Each computation returns its output line and the length of its decimal text.

    static (string Text, int Digits) Factorial()
    {
        BigInteger f = BigInteger.One;
        for (int k = 2; k <= 6000; k++) f *= k;
        string t = f.ToString();
        int sum = 0;
        foreach (char c in t) sum += c - '0';
        return ("6000!: " + t.Length + " digits, sum " + sum, t.Length);
    }

    static (string Text, int Digits) Fibonacci()
    {
        BigInteger a = BigInteger.Zero, b = BigInteger.One;
        for (int k = 0; k < 100_000; k++) (a, b) = (b, a + b);
        string t = a.ToString();
        return ("fib(100000): " + t.Length + " digits, last " + t.Substring(t.Length - 20), t.Length);
    }

    static (string Text, int Digits) Sqrt2()
    {
        BigInteger s = BigInteger.Pow(10, 2000) * 2;
        BigInteger x = BigInteger.Pow(10, 999) * 14;
        for (int k = 0; k < 12; k++) x = (x + s / x) / 2;
        string t = x.ToString();
        return (Decimals("sqrt(2)", t), t.Length);
    }

    static (string Text, int Digits) Euler()
    {
        BigInteger term = BigInteger.Pow(10, 1010), e = term;
        for (int k = 1; k <= 459; k++)
        {
            term /= k;
            e += term;
        }
        e /= BigInteger.Pow(10, 10);
        string t = e.ToString();
        return (Decimals("e", t), t.Length);
    }

    public static void Main(string[] args)
    {
        int r = args.Length > 0 ? int.Parse(args[0]) : 1;
        var last = new (string Text, int Digits)[0];
        long digits = 0;
        for (int i = 0; i < r; i++)
        {
            last = new[] { Factorial(), Fibonacci(), Sqrt2(), Euler() };
            foreach (var l in last) digits += l.Digits;
        }
        var output = new StringBuilder();
        foreach (var l in last) output.Append(l.Text).Append('\n');
        output.Append("digits: ").Append(digits).Append('\n');
        Console.Out.Write(output.ToString());
    }
}
