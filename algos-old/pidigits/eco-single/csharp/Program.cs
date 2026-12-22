// pidigits, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// the spigot of Gibbons (num, acc, den), one term per step and one digit test with two
// divisions, with the multiprecision integers of the standard library (System.Numerics.BigInteger).

using System.Numerics;
using System.Text;

public static class Program
{
    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 27;
        var output = new StringBuilder();
        BigInteger num = BigInteger.One, acc = BigInteger.Zero, den = BigInteger.One;
        char[] line = new char[10];
        int i = 0;
        for (long k = 1; i < n; k++)
        {
            long k2 = 2 * k + 1;
            acc = (acc + num * 2) * k2;
            den *= k2;
            num *= k;
            if (num > acc) continue;
            BigInteger d3 = (num * 3 + acc) / den;
            BigInteger d4 = (num * 4 + acc) / den;
            if (d3 != d4) continue;
            int digit = (int)d3;
            line[i % 10] = (char)('0' + digit);
            i++;
            if (i % 10 == 0) output.Append(line).Append("\t:").Append(i).Append('\n');
            acc = (acc - den * digit) * 10;
            num *= 10;
        }
        if (i % 10 != 0)
        {
            for (int j = i % 10; j < 10; j++) line[j] = ' ';
            output.Append(line).Append("\t:").Append(i).Append('\n');
        }
        Console.Out.Write(output.ToString());
    }
}
