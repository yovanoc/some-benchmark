// binarytrees, opt table (SPEC.md §5.4): a copy of the multi program, as §5.4 allows when no family
// gains 3 %; the trials and their measurements are in JOURNAL.md. T threads taking blocks of trees
// from an atomic counter, deepest first, took 1.05 × the multi's time on the bench machine with the
// two big trees made among the small ones, and 1.07 × with them made first on the main thread;
// Java's standard library has no arena (family 7), and tuning the collector is forbidden by §5.4.
// The multi's description follows.
//
// binarytrees, multi table (SPEC.md, annex A.2): the single's algorithm and trees (one Java object
// per node, new Node(), the node before its children, each tree dropped as soon as it is checked).
// The stretch tree and the long-lived tree are made on the main thread; the 2^(maxD - d + minD)
// trees of each depth are split into T contiguous static blocks, thread t making
// it*(t+1)/T - it*t/T of them, on T standard threads (java.lang.Thread) created then joined at
// every depth. T = BENCH_CPU, else the number of logical processors.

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

    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
            // unset or not a number: the number of processors
        }
        return Runtime.getRuntime().availableProcessors();
    }

    public static void main(String[] args) throws InterruptedException {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 21;
        int nt = threads();
        int minDepth = 4;
        int maxDepth = Math.max(minDepth + 2, n);
        int stretch = maxDepth + 1;

        System.out.print("stretch tree of depth " + stretch + "\t check: " + check(make(stretch)) + "\n");

        Node longLived = make(maxDepth);
        for (int d = minDepth; d <= maxDepth; d += 2) {
            long it = 1L << (maxDepth - d + minDepth);
            long[] checks = new long[nt];
            Thread[] workers = new Thread[nt];
            for (int t = 0; t < nt; t++) {
                long count = it * (t + 1) / nt - it * t / nt;
                int depth = d, slot = t;
                workers[t] = new Thread(() -> {
                    long c = 0;
                    for (long i = 0; i < count; i++) {
                        c += check(make(depth));
                    }
                    checks[slot] = c;
                });
                workers[t].start();
            }
            long c = 0;
            for (int t = 0; t < nt; t++) {
                workers[t].join();
                c += checks[t];
            }
            System.out.print(it + "\t trees of depth " + d + "\t check: " + c + "\n");
        }
        System.out.print("long lived tree of depth " + maxDepth + "\t check: " + check(longLived) + "\n");
    }
}
