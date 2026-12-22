// binarytrees, multi table (SPEC.md, annex A.2): the single's algorithm and trees (one .NET object
// per node, new Node(), the node before its children, each tree dropped as soon as it is checked).
// The stretch tree and the long-lived tree are made on the main thread; the 2^(maxD - d + minD)
// trees of each depth are split into T contiguous static blocks, thread t making
// it*(t+1)/T - it*t/T of them, on T standard threads (System.Threading.Thread) created then joined
// at every depth. T = BENCH_CPU, else the number of logical processors.

public static class Program
{
    sealed class Node
    {
        public Node Left, Right;
    }

    static Node Make(int d)
    {
        var n = new Node();
        if (d > 0)
        {
            n.Left = Make(d - 1);
            n.Right = Make(d - 1);
        }
        return n;
    }

    static long Check(Node n) => n.Left == null ? 1 : 1 + Check(n.Left) + Check(n.Right);

    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount;

    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 21;
        int nt = Threads();
        int minDepth = 4;
        int maxDepth = Math.Max(minDepth + 2, n);
        int stretch = maxDepth + 1;

        Console.Write($"stretch tree of depth {stretch}\t check: {Check(Make(stretch))}\n");

        var longLived = Make(maxDepth);
        for (int d = minDepth; d <= maxDepth; d += 2)
        {
            long it = 1L << (maxDepth - d + minDepth);
            var checks = new long[nt];
            var workers = new Thread[nt];
            for (int t = 0; t < nt; t++)
            {
                long count = it * (t + 1) / nt - it * t / nt;
                int depth = d, slot = t;
                workers[t] = new Thread(() =>
                {
                    long c = 0;
                    for (long i = 0; i < count; i++)
                    {
                        c += Check(Make(depth));
                    }
                    checks[slot] = c;
                });
                workers[t].Start();
            }
            long sum = 0;
            for (int t = 0; t < nt; t++)
            {
                workers[t].Join();
                sum += checks[t];
            }
            Console.Write($"{it}\t trees of depth {d}\t check: {sum}\n");
        }
        Console.Write($"long lived tree of depth {maxDepth}\t check: {Check(longLived)}\n");
    }
}
