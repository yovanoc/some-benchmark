// binary-trees, multithreaded, the plain algorithm of the multi-thread table (see multi/README.md):
// the single-thread algorithm, the trees of each depth shared between BENCH_CPU java.lang.Threads
// (contiguous blocks) for every depth; each node a Java object (default garbage collector).

public final class BinaryTrees {
    static final class Node {
        Node left, right;
    }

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

    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
        }
        return Runtime.getRuntime().availableProcessors();
    }

    public static void main(String[] args) throws InterruptedException {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 21;
        int nt = threads();
        int minDepth = 4;
        int maxDepth = Math.max(minDepth + 2, n);
        int stretch = maxDepth + 1;
        StringBuilder out = new StringBuilder();
        out.append("stretch tree of depth ").append(stretch).append("\t check: ").append(check(bottomUp(stretch))).append('\n');
        Node longLived = bottomUp(maxDepth);
        for (int d = minDepth; d <= maxDepth; d += 2) {
            long iterations = 1L << (maxDepth - d + minDepth);
            long[] checks = new long[nt];
            Thread[] running = new Thread[nt];
            for (int t = 0; t < nt; t++) {
                long count = iterations * (t + 1) / nt - iterations * t / nt;
                int depth = d, slot = t;
                running[t] = new Thread(() -> {
                    long c = 0;
                    for (long i = 0; i < count; i++) c += check(bottomUp(depth));
                    checks[slot] = c;
                });
                running[t].start();
            }
            long c = 0;
            for (int t = 0; t < nt; t++) {
                running[t].join();
                c += checks[t];
            }
            out.append(iterations).append("\t trees of depth ").append(d).append("\t check: ").append(c).append('\n');
        }
        out.append("long lived tree of depth ").append(maxDepth).append("\t check: ").append(check(longLived)).append('\n');
        System.out.print(out);
    }
}
