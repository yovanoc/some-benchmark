// fannkuch-redux, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// permutations in counting order of single/c/main.c, each one copied and flipped
// element by element; no vector, no shuffle table, no packed integer.

public static class Program
{
    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 11;
        int[] perm = new int[16], perm1 = new int[16], count = new int[16];
        int maxFlips = 0, checksum = 0, permCount = 0, r = n;
        for (int i = 0; i < n; i++) perm1[i] = i;
        while (true)
        {
            while (r != 1)
            {
                count[r - 1] = r;
                r--;
            }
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
            checksum += permCount % 2 == 0 ? flips : -flips;
            while (true)
            {
                if (r == n)
                {
                    Console.Out.Write($"{checksum}\nPfannkuchen({n}) = {maxFlips}\n");
                    return;
                }
                int p0 = perm1[0];
                for (int i = 0; i < r; i++) perm1[i] = perm1[i + 1];
                perm1[r] = p0;
                if (--count[r] > 0) break;
                r++;
            }
            permCount++;
        }
    }
}
