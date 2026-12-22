// pidigits, opt (SPEC.md, §5.4 and annex A.10): a copy of the single program (csharp-single),
// the case §5.4 expects for pidigits: the spigot is sequential, each term needing the previous one
// (see JOURNAL.md, opt table). The single's description follows.
//
// pidigits, single (SPEC.md, annex A.10): Gibbons' spigot on multiprecision integers. For each term
// k: acc = (acc + 2 * num) * (2k + 1), den = den * (2k + 1), num = num * k; when num <= acc, two
// long divisions d3 = (3 * num + acc) / den and d4 = (4 * num + acc) / den; when they agree, d3 is
// the next digit, printed (10 a line, then a tab and the count) and taken out:
// acc = (acc - d3 * den) * 10, num = num * 10.
// The arithmetic is written here: magnitudes in 32-bit limbs in base 2^32, least significant first,
// no leading zero limb, in an array that at least doubles when it runs out of room, plus a sign
// that only acc uses; the six numbers acc, num, den, t, d3 and d4 are created once and every
// operation writes its result into the array of its variable; 64-bit intermediate products and
// carries; one-pass addition and subtraction, multiplication by a one-limb number; Knuth's
// algorithm D for the long division, whose normalized copies are the only arrays allocated in the
// loop.

using System.Text;

public static class Program
{
    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 27;
        using var output = new BufferedStream(Console.OpenStandardOutput());
        Big num = new Big(1), acc = new Big(0), den = new Big(1);
        Big t = new Big(0), d3 = new Big(0), d4 = new Big(0);
        uint k = 0;
        int i = 0;
        while (i < n)
        {
            k++;
            uint k2 = 2 * k + 1;
            t.MulFrom(num, 2); // acc = (acc + 2 * num) * k2
            acc.AddSigned(t, false);
            acc.MulSmall(k2);
            den.MulSmall(k2);
            num.MulSmall(k);
            if (Big.Cmp(num, acc) > 0) continue; // true too when acc < 0
            d3.MulFrom(num, 3); // d3 = (3 * num + acc) / den, acc >= num > 0 here
            d3.AddAbs(acc);
            d3.Div(den);
            d4.MulFrom(num, 4); // d4 = (4 * num + acc) / den
            d4.AddAbs(acc);
            d4.Div(den);
            if (Big.Cmp(d3, d4) != 0) continue;
            uint digit = d3.N > 0 ? d3.D[0] : 0u;
            output.WriteByte((byte)('0' + digit));
            i++;
            if (i % 10 == 0) WriteAscii(output, "\t:" + i + "\n");
            t.MulFrom(den, digit); // acc = (acc - d3 * den) * 10
            acc.AddSigned(t, true);
            acc.MulSmall(10);
            num.MulSmall(10);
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

// An integer: magnitude D[0..N), least significant limb first, D[N - 1] != 0 (N = 0 for zero), and a
// sign (zero is positive).
sealed class Big
{
    public uint[] D;
    public int N;
    public bool Neg;

    public Big(uint v)
    {
        D = new uint[] { v };
        N = 1;
        Trim();
    }

    void Trim()
    {
        while (N > 0 && D[N - 1] == 0) N--;
    }

    // Sets the length to len limbs, the first ones kept and the new ones zero; the array at least
    // doubles when it runs out of room.
    void Resize(int len)
    {
        if (len > D.Length) Array.Resize(ref D, Math.Max(len, 2 * D.Length));
        if (len > N) Array.Clear(D, N, len - N);
        N = len;
    }

    void Push(uint v)
    {
        Resize(N + 1);
        D[N - 1] = v;
    }

    // |this| = |this| + |y|: one pass, carry propagated.
    public void AddAbs(Big y)
    {
        if (N < y.N) Resize(y.N);
        uint[] x = D, yd = y.D;
        ulong carry = 0;
        int i = 0;
        for (; i < y.N; i++)
        {
            ulong s = (ulong)x[i] + yd[i] + carry;
            x[i] = (uint)s;
            carry = s >> 32;
        }
        for (; i < N; i++)
        {
            ulong s = x[i] + carry;
            x[i] = (uint)s;
            carry = s >> 32;
        }
        if (carry != 0) Push((uint)carry);
    }

    // |this| = |this| - |y|, |this| >= |y|: one pass, borrow propagated.
    void SubAbs(Big y)
    {
        uint[] x = D, yd = y.D;
        ulong borrow = 0;
        int i = 0;
        for (; i < y.N; i++)
        {
            ulong t = (ulong)x[i] - yd[i] - borrow;
            x[i] = (uint)t;
            borrow = t >> 63;
        }
        for (; i < N; i++)
        {
            ulong t = x[i] - borrow;
            x[i] = (uint)t;
            borrow = t >> 63;
        }
        Trim();
    }

    // |this| = |y| - |this|, |y| >= |this|: one pass, borrow propagated.
    void RSubAbs(Big y)
    {
        Resize(y.N);
        uint[] x = D, yd = y.D;
        ulong borrow = 0;
        for (int i = 0; i < y.N; i++)
        {
            ulong t = (ulong)yd[i] - x[i] - borrow;
            x[i] = (uint)t;
            borrow = t >> 63;
        }
        Trim();
    }

    // this = this + y (yneg false) or this - y (yneg true), y >= 0: equal signs add the magnitudes,
    // else the smaller magnitude is subtracted from the larger, which gives its sign.
    public void AddSigned(Big y, bool yneg)
    {
        if (Neg == yneg)
        {
            AddAbs(y);
        }
        else if (CmpAbs(this, y) >= 0)
        {
            SubAbs(y);
        }
        else
        {
            RSubAbs(y);
            Neg = yneg;
        }
        if (N == 0) Neg = false;
    }

    // this = a * m, a >= 0: one pass, 64-bit carry.
    public void MulFrom(Big a, uint m)
    {
        Resize(a.N);
        uint[] x = D, ad = a.D;
        ulong carry = 0;
        for (int i = 0; i < a.N; i++)
        {
            ulong p = (ulong)ad[i] * m + carry;
            x[i] = (uint)p;
            carry = p >> 32;
        }
        if (carry != 0) Push((uint)carry);
        Trim(); // m = 0
    }

    // this = this * m: one pass, 64-bit carry; the sign stays.
    public void MulSmall(uint m)
    {
        uint[] x = D;
        ulong carry = 0;
        for (int i = 0; i < N; i++)
        {
            ulong p = (ulong)x[i] * m + carry;
            x[i] = (uint)p;
            carry = p >> 32;
        }
        if (carry != 0) Push((uint)carry);
        Trim(); // m = 0
    }

    // this = this / m, this >= 0: one pass from the most significant limb.
    void DivSmall(uint m)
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
    }

    // this = this / b, this >= 0 and b > 0, truncated: 0 if this < b, DivSmall if b has one limb,
    // else Knuth's algorithm D (TAOCP vol. 2, 4.3.1) in base 2^32 on copies of this and b shifted
    // left until the top bit of b is set, the quotient written into this array.
    public void Div(Big b)
    {
        if (Cmp(this, b) < 0)
        {
            N = 0;
            return;
        }
        if (b.N == 1)
        {
            DivSmall(b.D[0]);
            return;
        }
        int m = N, n = b.N;
        uint[] a = D, v = b.D;
        int s = System.Numerics.BitOperations.LeadingZeroCount(v[n - 1]);
        // The ulong shift by 32 (s = 0) gives 0, where a uint shift would take the count modulo 32.
        uint[] vn = new uint[n];
        for (int i = n - 1; i > 0; i--) vn[i] = v[i] << s | (uint)((ulong)v[i - 1] >> (32 - s));
        vn[0] = v[0] << s;
        uint[] un = new uint[m + 1];
        un[m] = (uint)((ulong)a[m - 1] >> (32 - s));
        for (int i = m - 1; i > 0; i--) un[i] = a[i] << s | (uint)((ulong)a[i - 1] >> (32 - s));
        un[0] = a[0] << s;
        N = m - n + 1; // every quotient limb is written below
        ulong vtop = vn[n - 1], vnext = vn[n - 2];
        for (int j = m - n; j >= 0; j--)
        {
            // Estimate from the two top limbs, corrected by the next limb of the divisor.
            ulong top = (ulong)un[j + n] << 32 | un[j + n - 1];
            ulong qhat = top / vtop, rhat = top % vtop;
            while (qhat >> 32 != 0 || qhat * vnext > (rhat << 32 | un[j + n - 2]))
            {
                qhat--;
                rhat += vtop;
                if (rhat >> 32 != 0) break;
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
            ulong last = (ulong)un[j + n] - carry - borrow;
            un[j + n] = (uint)last;
            if (last >> 63 != 0)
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
            a[j] = (uint)qhat;
        }
        Trim();
    }

    // Magnitudes: number of limbs, then limbs from the most significant.
    static int CmpAbs(Big a, Big b)
    {
        if (a.N != b.N) return a.N < b.N ? -1 : 1;
        for (int i = a.N - 1; i >= 0; i--)
        {
            if (a.D[i] != b.D[i]) return a.D[i] < b.D[i] ? -1 : 1;
        }
        return 0;
    }

    // Sign, then magnitudes.
    public static int Cmp(Big a, Big b)
    {
        if (a.Neg != b.Neg) return a.Neg ? -1 : 1;
        return a.Neg ? CmpAbs(b, a) : CmpAbs(a, b);
    }
}
