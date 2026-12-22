// Optimized table (see SPEC.md, section 5.4): the program of the multi-thread table. C# has no arena, and
// the trees cut into chunks on Parallel.For measured slower on this input (3.40 s against 2.76 s:
// the workers and the .NET garbage collector share the same cores), and an optimized program is
// never slower than the single and multi programs of its language.
//
// binary-trees, multithreaded, the plain algorithm of the multi-thread table (see multi/README.md):
// the single-thread algorithm, the trees of each depth shared between BENCH_CPU
// System.Threading.Threads (contiguous blocks) for every depth; each node a .NET object.

using System.Text;

public static class Program
{
    sealed class Node
    {
        public Node Left, Right;
    }

    static Node BottomUp(int depth)
    {
        var n = new Node();
        if (depth > 0)
        {
            n.Left = BottomUp(depth - 1);
            n.Right = BottomUp(depth - 1);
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
        var output = new StringBuilder();
        output.Append($"stretch tree of depth {stretch}\t check: {Check(BottomUp(stretch))}\n");
        var longLived = BottomUp(maxDepth);
        for (int d = minDepth; d <= maxDepth; d += 2)
        {
            long iterations = 1L << (maxDepth - d + minDepth);
            var checks = new long[nt];
            var running = new Thread[nt];
            for (int t = 0; t < nt; t++)
            {
                long count = iterations * (t + 1) / nt - iterations * t / nt;
                int depth = d, slot = t;
                running[t] = new Thread(() =>
                {
                    long c = 0;
                    for (long i = 0; i < count; i++) c += Check(BottomUp(depth));
                    checks[slot] = c;
                });
                running[t].Start();
            }
            long sum = 0;
            for (int t = 0; t < nt; t++)
            {
                running[t].Join();
                sum += checks[t];
            }
            output.Append($"{iterations}\t trees of depth {d}\t check: {sum}\n");
        }
        output.Append($"long lived tree of depth {maxDepth}\t check: {Check(longLived)}\n");
        Console.Out.Write(output.ToString());
    }
}
