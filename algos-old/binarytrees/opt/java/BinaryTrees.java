// binary-trees, optimized table (see SPEC.md, section 5.4): the single-thread algorithm, with the trees
// of every depth cut into chunks run by a fixed pool of BENCH_CPU threads (ExecutorService,
// dynamic chunks). Java has no arena: each node stays a Java object (default garbage collector).
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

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

    public static void main(String[] args) throws Exception {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 21;
        int nt = threads();
        int minDepth = 4;
        int maxDepth = Math.max(minDepth + 2, n);
        int stretch = maxDepth + 1;
        StringBuilder out = new StringBuilder();
        out.append("stretch tree of depth ").append(stretch).append("\t check: ").append(check(bottomUp(stretch))).append('\n');
        Node longLived = bottomUp(maxDepth);
        int nd = (maxDepth - minDepth) / 2 + 1;
        ExecutorService pool = Executors.newFixedThreadPool(nt);
        List<List<Future<Long>>> parts = new ArrayList<>();
        for (int k = 0; k < nd; k++) {
            int depth = minDepth + 2 * k;
            long it = 1L << (maxDepth - depth + minDepth);
            long cs = Math.max(1, it / (8L * nt));
            List<Future<Long>> fs = new ArrayList<>();
            for (long done = 0; done < it; done += cs) {
                long count = Math.min(cs, it - done);
                fs.add(pool.submit(() -> {
                    long c = 0;
                    for (long i = 0; i < count; i++) c += check(bottomUp(depth));
                    return c;
                }));
            }
            parts.add(fs);
        }
        for (int k = 0; k < nd; k++) {
            int d = minDepth + 2 * k;
            long c = 0;
            for (Future<Long> f : parts.get(k)) c += f.get();
            out.append(1L << (maxDepth - d + minDepth)).append("\t trees of depth ").append(d).append("\t check: ").append(c).append('\n');
        }
        pool.shutdown();
        out.append("long lived tree of depth ").append(maxDepth).append("\t check: ").append(check(longLived)).append('\n');
        System.out.print(out);
    }
}
