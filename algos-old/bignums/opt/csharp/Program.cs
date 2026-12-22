// bignums, optimized table (see SPEC.md, section 5.4): the single-thread algorithm, with the 4r
// computations (four per round, every round independent) taken one by one from an atomic counter by
// BENCH_CPU System.Threading.Threads; the lines of the last round are printed. As in the
// single-thread table (see single/README.md): 6000!, fib(100000), sqrt(2) and e to 1000 decimals on
// multiprecision integers (Newton and a fixed-point series), each converted to decimal text, the
// whole repeated r times, with the multiprecision arithmetic written here: magnitudes in 32-bit
// limbs (base 2^32, least significant first) in a growable array, 64-bit intermediate products,
// schoolbook operations, Knuth's algorithm D for the long division, decimal text by repeated
// division by 10^9.
// Not verified: written without the C# toolchain (dotnet is not installed here).

using System.Text;

public static class Program
{
    // Decimal text of x, by repeated division of a copy by 10^9.
    static string Text(Big x)
    {
        var t = new Big(x);
        var chunks = new uint[x.N * 10 / 9 + 2];
        int k = 0;
        while (t.N > 0) chunks[k++] = t.DivSmall(1000000000);
        if (k == 0) return "0";
        var sb = new StringBuilder(9 * k);
        sb.Append(chunks[--k]);
        while (k > 0) sb.Append(chunks[--k].ToString("D9"));
        return sb.ToString();
    }

    static Big Power10(int e)
    {
        var x = new Big(1);
        for (int i = 0; i < e; i++) x.MulSmall(x, 10);
        return x;
    }

    static string Decimals(string name, string t) => $"{name}: {t[0]}.{t.Substring(1, 10)} ... {t.Substring(t.Length - 20)}";

    static string Factorial()
    {
        var f = new Big(1);
        for (uint k = 2; k <= 6000; k++) f.MulSmall(f, k);
        string t = Text(f);
        long sum = 0;
        foreach (char c in t) sum += c - '0';
        return $"6000!: {t.Length} digits, sum {sum}";
    }

    static string Fibonacci()
    {
        Big a = new Big(0), b = new Big(1);
        for (int k = 0; k < 100000; k++) // (a, b) = (b, a + b)
        {
            a.Add(b);
            (a, b) = (b, a);
        }
        string t = Text(a);
        return $"fib(100000): {t.Length} digits, last {t.Substring(t.Length - 20)}";
    }

    static string Sqrt2()
    {
        Big s = Power10(2000); // s = 2 * 10^2000
        s.MulSmall(s, 2);
        Big x = Power10(999); // x = 14 * 10^999 (1.4)
        x.MulSmall(x, 14);
        var q = new Big();
        for (int k = 0; k < 12; k++) // x = (x + s / x) / 2
        {
            q.Divide(s, x);
            x.Add(q);
            x.DivSmall(2);
        }
        return Decimals("sqrt(2)", Text(x));
    }

    static string Euler()
    {
        Big one = Power10(1010); // fixed point: 1010 decimals
        Big term = new Big(one), e = new Big(one);
        for (uint k = 1; k < 460; k++) // term = term / k ; e = e + term
        {
            term.DivSmall(k);
            e.Add(term);
        }
        e.Divide(e, Power10(10)); // keep 1000 decimals
        return Decimals("e", Text(e));
    }

    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount;

    public static void Main(string[] args)
    {
        int r = Math.Max(1, args.Length > 0 ? int.Parse(args[0]) : 1);
        int tasks = 4 * r, next = -1;
        var rounds = new string[tasks];
        var running = new Thread[Threads()];
        for (int w = 0; w < running.Length; w++)
        {
            running[w] = new Thread(() =>
            {
                for (int j; (j = Interlocked.Increment(ref next)) < tasks;)
                    rounds[j] = (j % 4) switch
                    {
                        0 => Factorial(),
                        1 => Fibonacci(),
                        2 => Sqrt2(),
                        _ => Euler(),
                    };
            });
            running[w].Start();
        }
        foreach (var t in running) t.Join();
        var output = new StringBuilder();
        for (int i = tasks - 4; i < tasks; i++) output.Append(rounds[i]).Append('\n');
        Console.Out.Write(output.ToString());
    }
}

// A natural number: D[0..N) least significant limb first, D[N-1] != 0, N = 0 for zero.
sealed class Big
{
    public uint[] D = new uint[4];
    public int N;

    public Big() { }

    public Big(uint v)
    {
        D[0] = v;
        N = 1;
        Trim();
    }

    public Big(Big y)
    {
        D = new uint[Math.Max(y.N, 1)];
        Array.Copy(y.D, D, y.N);
        N = y.N;
    }

    // Grows the capacity to at least cap (twofold at least), keeping the limbs.
    void Reserve(int cap)
    {
        if (cap > D.Length) Array.Resize(ref D, Math.Max(cap, 2 * D.Length));
    }

    void Trim()
    {
        while (N > 0 && D[N - 1] == 0) N--;
    }

    public void Set(Big y)
    {
        Reserve(y.N);
        Array.Copy(y.D, D, y.N);
        N = y.N;
    }

    public static int Cmp(Big a, Big b)
    {
        if (a.N != b.N) return a.N < b.N ? -1 : 1;
        for (int i = a.N - 1; i >= 0; i--)
            if (a.D[i] != b.D[i]) return a.D[i] < b.D[i] ? -1 : 1;
        return 0;
    }

    // this += y
    public void Add(Big y)
    {
        int m = Math.Max(N, y.N);
        Reserve(m + 1);
        ulong carry = 0;
        for (int i = 0; i < m; i++)
        {
            ulong s = carry + (i < N ? D[i] : 0UL) + (i < y.N ? y.D[i] : 0UL);
            D[i] = (uint)s;
            carry = s >> 32;
        }
        D[m] = (uint)carry;
        N = m + 1;
        Trim();
    }
    // this = a * m (this may be a)
    public void MulSmall(Big a, uint m)
    {
        int an = a.N;
        Reserve(an + 1);
        ulong carry = 0;
        for (int i = 0; i < an; i++)
        {
            ulong p = (ulong)a.D[i] * m + carry;
            D[i] = (uint)p;
            carry = p >> 32;
        }
        D[an] = (uint)carry;
        N = an + 1;
        Trim();
    }

    // this = this / m, returns this % m
    public uint DivSmall(uint m)
    {
        ulong rem = 0;
        for (int i = N - 1; i >= 0; i--)
        {
            ulong cur = rem << 32 | D[i];
            D[i] = (uint)(cur / m);
            rem = cur % m;
        }
        Trim();
        return (uint)rem;
    }

    // this = a / b (truncated), Knuth's algorithm D; this may be a, not b.
    public void Divide(Big a, Big b)
    {
        if (b.N == 1)
        {
            Set(a);
            DivSmall(b.D[0]);
            return;
        }
        if (Cmp(a, b) < 0)
        {
            N = 0;
            return;
        }
        int m = a.N, n = b.N;
        int s = System.Numerics.BitOperations.LeadingZeroCount(b.D[n - 1]);
        uint[] vn = new uint[n], un = new uint[m + 1];
        for (int i = n - 1; i > 0; i--) vn[i] = b.D[i] << s | (uint)((ulong)b.D[i - 1] >> (32 - s));
        vn[0] = b.D[0] << s;
        un[m] = (uint)((ulong)a.D[m - 1] >> (32 - s));
        for (int i = m - 1; i > 0; i--) un[i] = a.D[i] << s | (uint)((ulong)a.D[i - 1] >> (32 - s));
        un[0] = a.D[0] << s;
        Reserve(m - n + 1);
        ulong vtop = vn[n - 1], vnext = vn[n - 2];
        for (int j = m - n; j >= 0; j--)
        {
            ulong num = (ulong)un[j + n] << 32 | un[j + n - 1];
            ulong qhat = num / vtop, rhat = num % vtop;
            while (qhat >> 32 != 0 || qhat * vnext > (rhat << 32 | un[j + n - 2]))
            {
                qhat--;
                rhat += vtop;
                if (rhat >> 32 != 0) break;
            }
            ulong carry = 0, borrow = 0;
            for (int i = 0; i < n; i++)
            {
                ulong p = qhat * vn[i] + carry;
                carry = p >> 32;
                ulong t = (ulong)un[i + j] - (uint)p - borrow;
                un[i + j] = (uint)t;
                borrow = t >> 63;
            }
            ulong tt = (ulong)un[j + n] - carry - borrow;
            un[j + n] = (uint)tt;
            if (tt >> 63 != 0) // qhat was one too large: add the divisor back
            {
                qhat--;
                carry = 0;
                for (int i = 0; i < n; i++)
                {
                    ulong u = (ulong)un[i + j] + vn[i] + carry;
                    un[i + j] = (uint)u;
                    carry = u >> 32;
                }
                un[j + n] += (uint)carry;
            }
            D[j] = (uint)qhat;
        }
        N = m - n + 1;
        Trim();
    }
}
