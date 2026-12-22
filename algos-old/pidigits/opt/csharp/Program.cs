// pidigits, optimized table (see SPEC.md, section 5.4): the program of the single-thread table, since no
// feature of the optimized table applies to this sequential computation; as there (see
// single/README.md): the spigot of Gibbons (num, acc, den), one term per step and one digit test
// with two divisions, with the multiprecision arithmetic written here: magnitudes in 32-bit limbs
// (base 2^32, least significant first) in a growable array plus a sign for acc, 64-bit
// intermediate products, schoolbook operations, Knuth's algorithm D for the long division.
// Not verified: written without the C# toolchain (dotnet is not installed here).

using System.Text;

public static class Program
{
    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 27;
        var output = new StringBuilder();
        Big num = new Big(1), acc = new Big(0), den = new Big(1), d3 = new Big(), d4 = new Big(), t = new Big();
        char[] line = new char[10];
        int i = 0;
        for (uint k = 1; i < n; k++)
        {
            uint k2 = 2 * k + 1;
            t.MulSmall(num, 2); // acc = (acc + 2 num) * k2
            acc.AddSigned(t, false);
            acc.MulSmall(acc, k2);
            den.MulSmall(den, k2); // den = den * k2
            num.MulSmall(num, k); // num = num * k
            if (acc.Neg || Big.Cmp(num, acc) > 0) continue;
            d3.MulSmall(num, 3); // d3 = (3 num + acc) / den
            d3.Add(acc);
            d3.Divide(d3, den);
            d4.MulSmall(num, 4); // d4 = (4 num + acc) / den
            d4.Add(acc);
            d4.Divide(d4, den);
            if (Big.Cmp(d3, d4) != 0) continue;
            uint digit = d3.N > 0 ? d3.D[0] : 0;
            line[i % 10] = (char)('0' + digit);
            i++;
            if (i % 10 == 0) output.Append(line).Append("\t:").Append(i).Append('\n');
            t.MulSmall(den, digit); // acc = (acc - digit den) * 10
            acc.AddSigned(t, true);
            acc.MulSmall(acc, 10);
            num.MulSmall(num, 10); // num = num * 10
        }
        if (i % 10 != 0)
        {
            for (int j = i % 10; j < 10; j++) line[j] = ' ';
            output.Append(line).Append("\t:").Append(i).Append('\n');
        }
        Console.Out.Write(output.ToString());
    }
}

// A natural number: D[0..N) least significant limb first, D[N-1] != 0, N = 0 for zero.
sealed class Big
{
    public uint[] D = new uint[4];
    public int N;
    public bool Neg; // sign, used by acc only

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

    // this -= y, this >= y
    void Sub(Big y)
    {
        ulong borrow = 0;
        for (int i = 0; i < N; i++)
        {
            ulong t = (ulong)D[i] - (i < y.N ? y.D[i] : 0UL) - borrow;
            D[i] = (uint)t;
            borrow = t >> 63;
        }
        Trim();
    }

    // this = y - this, y >= this
    void RSub(Big y)
    {
        Reserve(y.N);
        ulong borrow = 0;
        for (int i = 0; i < y.N; i++)
        {
            ulong t = (ulong)y.D[i] - (i < N ? D[i] : 0UL) - borrow;
            D[i] = (uint)t;
            borrow = t >> 63;
        }
        N = y.N;
        Trim();
    }

    // (this, Neg) += (y, yneg): signed addition of magnitude and sign
    public void AddSigned(Big y, bool yneg)
    {
        if (Neg == yneg) Add(y);
        else if (Cmp(this, y) >= 0) Sub(y);
        else
        {
            RSub(y);
            Neg = yneg;
        }
        if (N == 0) Neg = false;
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
