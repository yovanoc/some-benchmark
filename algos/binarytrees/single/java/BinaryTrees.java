// binarytrees, single table (SPEC.md, annex A.2), on one thread. Perfect binary trees whose nodes
// hold their two children and nothing else, one Java object per node (new Node(), the default
// garbage collector and heap settings), the node allocated before its children, left then right.
// check counts the nodes recursively; each tree is dropped (its last reference ends) as soon as it
// is checked. A stretch tree of depth maxD + 1, then a long-lived tree of depth maxD kept to the
// end, then 2^(maxD - d + minD) trees of each depth d = minD, minD + 2, ..., maxD.

public final class BinaryTrees {
    static final class Node {
        Node left, right;
    }

    static Node make(int d) {
        Node n = new Node();
        if (d > 0) {
            n.left = make(d - 1);
            n.right = make(d - 1);
        }
        return n;
    }

    static long check(Node n) {
        return n.left == null ? 1 : 1 + check(n.left) + check(n.right);
    }

    public static void main(String[] args) {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 21;
        int minDepth = 4;
        int maxDepth = Math.max(minDepth + 2, n);
        int stretch = maxDepth + 1;

        System.out.print("stretch tree of depth " + stretch + "\t check: " + check(make(stretch)) + "\n");

        Node longLived = make(maxDepth);
        for (int d = minDepth; d <= maxDepth; d += 2) {
            long it = 1L << (maxDepth - d + minDepth);
            long c = 0;
            for (long i = 0; i < it; i++) {
                c += check(make(d));
            }
            System.out.print(it + "\t trees of depth " + d + "\t check: " + c + "\n");
        }
        System.out.print("long lived tree of depth " + maxDepth + "\t check: " + check(longLived) + "\n");
    }
}
