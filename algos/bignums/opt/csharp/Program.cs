// bignums, opt (SPEC.md, §5.4 and annex A.1): the single program (csharp-single), plus family 1
// (standard threads, free split). The rounds run one after the other; inside a round, its four
// independent computations are taken one by one, longest first, from an atomic counter
// (Interlocked) by min(BENCH_CPU, 4) threads (Thread, the calling one included), each with its own
// integers. No other family is used: the limbs are already a uint[] of values (families 3 and 6);
// forced inlining (family 4, AggressiveInlining) was not tried, without a toolchain to measure it.
// The computations, on multiprecision naturals, each converted to decimal text: 6000! (f = f * k for
// k = 2..6000), fib(100000) (a = a + b, then a and b swapped), sqrt(2) to 1000 decimals
// (s = 2 * 10^2000, x = 14 * 10^999, twelve Newton steps x = (x + s / x) / 2) and e to 1000
// decimals (term = 10^1010, e = term, then term = term / k and e = e + term for k = 1..459, and
// e = e / 10^10). The four run r times; the lines of the last round are printed, then the total
// length of the 4r decimal texts.
// The arithmetic is written here: 32-bit limbs in base 2^32, least significant first, no leading
// zero limb, in a uint[] that at least doubles when it lacks room (Array.Resize); 64-bit
// intermediate products and carries; one-pass addition, and multiplication and division by a
// one-limb number; Knuth's algorithm D for the long division; decimal text by repeated division of
// a copy by 10^9.
// Not verified: written without the C# toolchain (dotnet is not installed here).

using System.Text;

public static class Program
{
    // Decimal text: repeated division of a copy by 10^9, the chunks written from the last one, on 9
    // digits padded with zeros except the first.
    static string Text(Big x)
    {
        var t = x.Copy();
        var chunks = new uint[x.N * 10 / 9 + 2]; // 32 N log10(2) / 9 + 1 at most
        int k = 0;
        while (t.N > 0) chunks[k++] = t.DivSmall(1_000_000_000);
        var s = new StringBuilder(9 * k + 1);
        s.Append(k == 0 ? 0u : chunks[--k]);
        while (k > 0) s.Append(chunks[--k].ToString("D9"));
        return s.ToString();
    }

    // 10^n: 1 multiplied n times by 10.
    static Big Power10(int n)
    {
        var x = Big.Small(1);
        for (int i = 0; i < n; i++) x.MulSmall(10);
        return x;
    }

    static string Decimals(string name, string t) =>
        name + ": " + t.Substring(0, 1) + "." + t.Substring(1, 10) + " ... " + t.Substring(t.Length - 20);

    // Each computation returns its output line and the length of its decimal text.

    static (string Text, int Digits) Factorial()
    {
        var f = Big.Small(1);
        for (uint k = 2; k <= 6000; k++) f.MulSmall(k);
        string t = Text(f);
        int sum = 0;
        foreach (char c in t) sum += c - '0';
        return ("6000!: " + t.Length + " digits, sum " + sum, t.Length);
    }

    static (string Text, int Digits) Fibonacci()
    {
        Big a = Big.Small(0), b = Big.Small(1);
        for (int k = 0; k < 100_000; k++)
        {
            a.Add(b);
            (a, b) = (b, a);
        }
        string t = Text(a);
        return ("fib(100000): " + t.Length + " digits, last " + t.Substring(t.Length - 20), t.Length);
    }

    static (string Text, int Digits) Sqrt2()
    {
        var s = Power10(2000);
        s.MulSmall(2);
        var x = Power10(999);
        x.MulSmall(14);
        for (int k = 0; k < 12; k++)
        {
            var q = Big.Divide(s, x);
            x.Add(q);
            x.DivSmall(2);
        }
        string t = Text(x);
        return (Decimals("sqrt(2)", t), t.Length);
    }

    static (string Text, int Digits) Euler()
    {
        var term = Power10(1010);
        var e = term.Copy();
        for (uint k = 1; k <= 459; k++)
        {
            term.DivSmall(k);
            e.Add(term);
        }
        e = Big.Divide(e, Power10(10));
        string t = Text(e);
        return (Decimals("e", t), t.Length);
    }

    // The indices of the four computations of a round (their lines), longest first.
    static readonly int[] Order = { 1, 0, 2, 3 };

    static (string Text, int Digits) Compute(int index) => index switch
    {
        0 => Factorial(),
        1 => Fibonacci(),
        2 => Sqrt2(),
        _ => Euler(),
    };

    // One round: its four independent computations taken one by one from an atomic counter by
    // `threads` threads, the calling one included.
    static (string Text, int Digits)[] Round(int threads)
    {
        var lines = new (string Text, int Digits)[4];
        int next = -1;
        void Work()
        {
            for (int i; (i = Interlocked.Increment(ref next)) < Order.Length;) lines[Order[i]] = Compute(Order[i]);
        }
        var helpers = new Thread[threads - 1];
        for (int h = 0; h < helpers.Length; h++)
        {
            helpers[h] = new Thread(Work);
            helpers[h].Start();
        }
        Work();
        foreach (var helper in helpers) helper.Join(); // Join: the lines of the helpers are visible here
        return lines;
    }

    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount;

    public static void Main(string[] args)
    {
        int r = args.Length > 0 ? int.Parse(args[0]) : 1;
        int threads = Math.Min(Threads(), Order.Length);
        var last = new (string Text, int Digits)[0];
        long digits = 0;
        for (int i = 0; i < r; i++)
        {
            last = Round(threads);
            foreach (var l in last) digits += l.Digits;
        }
        var output = new StringBuilder();
        foreach (var l in last) output.Append(l.Text).Append('\n');
        output.Append("digits: ").Append(digits).Append('\n');
        Console.Out.Write(output.ToString());
    }
}

// A natural number: limbs D[0..N) least significant first, D[N - 1] != 0, N = 0 for zero.
sealed class Big
{
    public uint[] D;
    public int N;

    public Big(uint[] d, int n)
    {
        D = d;
        N = n;
    }

    public static Big Small(uint v)
    {
        var x = new Big(new uint[] { v }, 1);
        x.Trim();
        return x;
    }

    public Big Copy()
    {
        var d = new uint[N];
        Array.Copy(D, d, N);
        return new Big(d, N);
    }

    void Trim()
    {
        while (N > 0 && D[N - 1] == 0) N--;
    }

    // Sets the length to len >= N, the new limbs zero; the array at least doubles when it lacks room.
    void Grow(int len)
    {
        if (len > D.Length) Array.Resize(ref D, Math.Max(len, 2 * D.Length));
        Array.Clear(D, N, len - N);
        N = len;
    }

    void Push(uint v)
    {
        Grow(N + 1);
        D[N - 1] = v;
    }

    // this = this + y: one pass, carry propagated.
    public void Add(Big y)
    {
        if (N < y.N) Grow(y.N);
        uint[] x = D, v = y.D;
        int i = 0, yn = y.N, xn = N;
        ulong carry = 0;
        for (; i < yn; i++)
        {
            ulong s = (ulong)x[i] + v[i] + carry;
            x[i] = (uint)s;
            carry = s >> 32;
        }
        for (; i < xn; i++)
        {
            ulong s = x[i] + carry;
            x[i] = (uint)s;
            carry = s >> 32;
        }
        if (carry != 0) Push((uint)carry);
    }

    // this = this * m: one pass, 64-bit carry.
    public void MulSmall(uint m)
    {
        uint[] x = D;
        int n = N;
        ulong carry = 0;
        for (int i = 0; i < n; i++)
        {
            ulong p = (ulong)x[i] * m + carry;
            x[i] = (uint)p;
            carry = p >> 32;
        }
        if (carry != 0) Push((uint)carry);
        Trim(); // m = 0
    }

    // this = this / m, returns this % m: one pass from the most significant limb.
    public uint DivSmall(uint m)
    {
        uint[] x = D;
        ulong rem = 0;
        for (int i = N - 1; i >= 0; i--)
        {
            ulong cur = rem << 32 | x[i];
            x[i] = (uint)(cur / m);
            rem = cur % m;
        }
        Trim();
        return (uint)rem;
    }

    // Number of limbs, then limbs from the most significant.
    static int Cmp(Big a, Big b)
    {
        if (a.N != b.N) return a.N < b.N ? -1 : 1;
        for (int i = a.N - 1; i >= 0; i--)
            if (a.D[i] != b.D[i]) return a.D[i] < b.D[i] ? -1 : 1;
        return 0;
    }

    // a / b, truncated: Knuth's algorithm D (TAOCP vol. 2, 4.3.1) in base 2^32, on copies of a and b
    // shifted left until the top bit of b is set; a one-limb divisor goes through DivSmall.
    public static Big Divide(Big a, Big b)
    {
        if (b.N == 1)
        {
            var quotient = a.Copy();
            quotient.DivSmall(b.D[0]);
            return quotient;
        }
        if (Cmp(a, b) < 0) return new Big(new uint[0], 0);
        int m = a.N, n = b.N;
        int s = System.Numerics.BitOperations.LeadingZeroCount(b.D[n - 1]);
        // The ulong shift gives 0 where a uint shift by 32 (s = 0) would shift by 0.
        var vn = new uint[n];
        for (int i = n - 1; i > 0; i--) vn[i] = b.D[i] << s | (uint)((ulong)b.D[i - 1] >> (32 - s));
        vn[0] = b.D[0] << s;
        var un = new uint[m + 1];
        un[m] = (uint)((ulong)a.D[m - 1] >> (32 - s));
        for (int i = m - 1; i > 0; i--) un[i] = a.D[i] << s | (uint)((ulong)a.D[i - 1] >> (32 - s));
        un[0] = a.D[0] << s;
        var q = new Big(new uint[m - n + 1], m - n + 1);
        ulong vtop = vn[n - 1], vnext = vn[n - 2];
        for (int j = m - n; j >= 0; j--)
        {
            // Estimate from the two top limbs, corrected by the next limb of the divisor.
            ulong top = (ulong)un[j + n] << 32 | un[j + n - 1];
            ulong qhat = top / vtop, rhat = top % vtop;
            while ((qhat >> 32) != 0 || qhat * vnext > (rhat << 32 | un[j + n - 2]))
            {
                qhat--;
                rhat += vtop;
                if ((rhat >> 32) != 0) break;
            }
            // un[j..j+n] -= qhat * vn
            ulong carry = 0, borrow = 0;
            for (int i = 0; i < n; i++)
            {
                ulong p = qhat * vn[i] + carry;
                carry = p >> 32;
                ulong t = (ulong)un[j + i] - (uint)p - borrow;
                un[j + i] = (uint)t;
                borrow = t >> 63;
            }
            ulong high = (ulong)un[j + n] - carry - borrow;
            un[j + n] = (uint)high;
            if ((high >> 63) != 0)
            {
                // qhat was one too large: add the divisor back.
                qhat--;
                carry = 0;
                for (int i = 0; i < n; i++)
                {
                    ulong sum = (ulong)un[j + i] + vn[i] + carry;
                    un[j + i] = (uint)sum;
                    carry = sum >> 32;
                }
                un[j + n] += (uint)carry;
            }
            q.D[j] = (uint)qhat;
        }
        q.Trim();
        return q;
    }
}
