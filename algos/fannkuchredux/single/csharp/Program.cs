// fannkuch-redux, single table (SPEC.md, annex A.3), one thread: the n! permutations of 0..n-1 in
// the counting order of the annex (perm1 rotated by the counters count), one by one; each is copied
// into perm and its prefix perm[0..k], k = perm[0], reversed element by element until perm[0] is 0.
// The three arrays are int[16]. Prints the checksum (flips added for even permutation indices,
// subtracted for odd ones) and the maximum number of flips.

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
            int flips = 0;
            for (int k = perm[0]; k != 0; k = perm[0])
            {
                for (int i = 0, h = (k + 1) / 2; i < h; i++)
                {
                    int t = perm[i];
                    perm[i] = perm[k - i];
                    perm[k - i] = t;
                }
                flips++;
            }
            maxFlips = Math.Max(maxFlips, flips);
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
                count[r]--;
                if (count[r] > 0) break;
                r++;
            }
            permCount++;
        }
    }
}
