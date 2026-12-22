// pidigits, eco-single (SPEC.md, annex A.10): Gibbons' spigot on System.Numerics.BigInteger, the
// multiprecision integers of the .NET standard library, whose multiplications take two BigIntegers:
// each multiplication by a small integer takes the integer converted implicitly to a BigInteger.
// For each term k: acc = (acc + 2 * num) * (2k + 1), den = den * (2k + 1), num = num * k; when
// num <= acc, d3 = (3 * num + acc) / den and d4 = (4 * num + acc) / den, truncated; when they agree,
// d3 is the next digit, printed (10 a line, then a tab and the count) and taken out:
// acc = (acc - d3 * den) * 10, num = num * 10.

using System.Numerics;
using System.Text;

public static class Program
{
    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 27;
        using var output = new BufferedStream(Console.OpenStandardOutput());
        BigInteger num = BigInteger.One, acc = BigInteger.Zero, den = BigInteger.One;
        long k = 0;
        int i = 0;
        while (i < n)
        {
            k++;
            long k2 = 2 * k + 1;
            acc = (acc + num * 2) * k2;
            den *= k2;
            num *= k;
            if (num > acc) continue;
            BigInteger d3 = (num * 3 + acc) / den;
            BigInteger d4 = (num * 4 + acc) / den;
            if (d3 != d4) continue;
            output.WriteByte((byte)('0' + (int)d3));
            i++;
            if (i % 10 == 0) WriteAscii(output, "\t:" + i + "\n");
            acc = (acc - d3 * den) * 10;
            num *= 10;
        }
        if (i % 10 != 0) // pad the last line to 10 characters
        {
            WriteAscii(output, new string(' ', 10 - i % 10) + "\t:" + i + "\n");
        }
        output.Flush();
    }

    static void WriteAscii(Stream output, string s)
    {
        byte[] bytes = Encoding.ASCII.GetBytes(s);
        output.Write(bytes, 0, bytes.Length);
    }
}
