// binary-trees, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// each node a Java object (default garbage collector and heap settings), each tree dropped as
// soon as it is checked; no pool and no arena.

public final class BinaryTreesSingle {
    static final class Node {
        Node left, right;
    }

    // The node is allocated before its children (left, then right), in the order of the C program.
    static Node bottomUp(int depth) {
        Node n = new Node();
        if (depth > 0) {
            n.left = bottomUp(depth - 1);
            n.right = bottomUp(depth - 1);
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
        StringBuilder out = new StringBuilder();
        out.append("stretch tree of depth ").append(stretch).append("\t check: ").append(check(bottomUp(stretch))).append('\n');
        Node longLived = bottomUp(maxDepth);
        for (int d = minDepth; d <= maxDepth; d += 2) {
            long iterations = 1L << (maxDepth - d + minDepth);
            long c = 0;
            for (long i = 0; i < iterations; i++) {
                c += check(bottomUp(d));
            }
            out.append(iterations).append("\t trees of depth ").append(d).append("\t check: ").append(c).append('\n');
        }
        out.append("long lived tree of depth ").append(maxDepth).append("\t check: ").append(check(longLived)).append('\n');
        System.out.print(out);
    }
}
