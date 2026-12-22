// fannkuch-redux, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table,
// the n! permutations, in the counting order of the single-thread program, cut into 16 blocks of
// indices per thread and run by Parallel.For (at most BENCH_CPU threads, dynamic chunks); each
// block rebuilds the generator state at its start (factorial number system).

public static class Program
{
    static void Block(int n, long first, long last, long[] checksums, int[] flipsOut, int slot)
    {
        long checksum = 0;
        int maxFlips = 0;
        if (first < last)
        {
            int[] perm = new int[16], perm1 = new int[16], count = new int[16];
            for (int i = 0; i < n; i++) perm1[i] = i;
            long idx = first, f = 1;
            for (int i = 1; i < n; i++) f *= i;
            for (int i = n - 1; i > 0; i--)
            {
                long d = idx / f;
                idx %= f;
                count[i] = i + 1 - (int)d;
                for (long s = 0; s < d; s++)
                {
                    int p0 = perm1[0];
                    for (int j = 0; j < i; j++) perm1[j] = perm1[j + 1];
                    perm1[i] = p0;
                }
                f /= i;
            }
            int r = 1;
            for (long p = first; ; p++)
            {
                Array.Copy(perm1, perm, n);
                int flips = 0, k;
                while ((k = perm[0]) != 0)
                {
                    int k2 = (k + 1) >> 1;
                    for (int i = 0; i < k2; i++)
                    {
                        int t = perm[i];
                        perm[i] = perm[k - i];
                        perm[k - i] = t;
                    }
                    flips++;
                }
                if (flips > maxFlips) maxFlips = flips;
                checksum += p % 2 == 0 ? flips : -flips;
                if (p + 1 == last) break;
                while (true)
                {
                    int p0 = perm1[0];
                    for (int i = 0; i < r; i++) perm1[i] = perm1[i + 1];
                    perm1[r] = p0;
                    if (--count[r] > 0) break;
                    r++;
                }
                while (r != 1)
                {
                    count[r - 1] = r;
                    r--;
                }
            }
        }
        checksums[slot] = checksum;
        flipsOut[slot] = maxFlips;
    }

    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount;

    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 11;
        int nt = Threads();
        long total = 1;
        for (int i = 2; i <= n; i++) total *= i;
        int blocks = nt * 16;
        var checksums = new long[blocks];
        var flips = new int[blocks];
        Parallel.For(0, blocks, new ParallelOptions { MaxDegreeOfParallelism = nt },
            b => Block(n, total * b / blocks, total * (b + 1) / blocks, checksums, flips, b));
        long checksum = 0;
        int maxFlips = 0;
        for (int b = 0; b < blocks; b++)
        {
            checksum += checksums[b];
            maxFlips = Math.Max(maxFlips, flips[b]);
        }
        Console.Out.Write($"{checksum}\nPfannkuchen({n}) = {maxFlips}\n");
    }
}
