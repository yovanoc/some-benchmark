// binarytrees, opt table (SPEC.md §5.4): a copy of the single program (csharp-single), as §5.4
// allows when no family gains 3 %; the trials and their measurements are in JOURNAL.md. Every tree
// is allocation, and .NET's default garbage collector (workstation) stops every thread at each
// collection: on the bench machine the multi takes 1.06 × the single's time and the opt with T
// threads on an atomic counter of tasks 1.05 ×. Server GC, the setting that collects in parallel,
// is runtime tuning, which §5.4 forbids; .NET's standard library has no arena (family 7). The
// single's description follows.
//
// binarytrees, single table (SPEC.md, annex A.2), on one thread. Perfect binary trees whose nodes
// hold their two children and nothing else, one .NET object per node (new Node(), the default
// garbage collector settings of the build), the node allocated before its children, left then
// right. Check counts the nodes recursively; each tree is dropped (its last reference ends) as soon
// as it is checked. A stretch tree of depth maxD + 1, then a long-lived tree of depth maxD kept to
// the end, then 2^(maxD - d + minD) trees of each depth d = minD, minD + 2, ..., maxD.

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

    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 21;
        int minDepth = 4;
        int maxDepth = Math.Max(minDepth + 2, n);
        int stretch = maxDepth + 1;

        Console.Write($"stretch tree of depth {stretch}\t check: {Check(Make(stretch))}\n");

        var longLived = Make(maxDepth);
        for (int d = minDepth; d <= maxDepth; d += 2)
        {
            long it = 1L << (maxDepth - d + minDepth);
            long c = 0;
            for (long i = 0; i < it; i++)
            {
                c += Check(Make(d));
            }
            Console.Write($"{it}\t trees of depth {d}\t check: {c}\n");
        }
        Console.Write($"long lived tree of depth {maxDepth}\t check: {Check(longLived)}\n");
    }
}
