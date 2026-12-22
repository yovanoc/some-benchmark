// binary-trees, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// each node a .NET object (default garbage collector settings of the build), each tree dropped
// as soon as it is checked; no pool and no arena.

using System.Text;

public static class Program
{
    sealed class Node
    {
        public Node Left, Right;
    }

    // The node is allocated before its children (left, then right), in the order of the C program.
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

    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 21;
        int minDepth = 4;
        int maxDepth = Math.Max(minDepth + 2, n);
        int stretch = maxDepth + 1;
        var output = new StringBuilder();
        output.Append($"stretch tree of depth {stretch}\t check: {Check(BottomUp(stretch))}\n");
        var longLived = BottomUp(maxDepth);
        for (int d = minDepth; d <= maxDepth; d += 2)
        {
            long iterations = 1L << (maxDepth - d + minDepth);
            long c = 0;
            for (long i = 0; i < iterations; i++) c += Check(BottomUp(d));
            output.Append($"{iterations}\t trees of depth {d}\t check: {c}\n");
        }
        output.Append($"long lived tree of depth {maxDepth}\t check: {Check(longLived)}\n");
        Console.Out.Write(output.ToString());
    }
}
