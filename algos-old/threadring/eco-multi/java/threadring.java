/*
 * Thread ring, Java version: 503 virtual threads linked by bounded queues (capacity 1) pass a token n times;
 * the thread that receives 0 is written.
 */
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.BlockingQueue;

public class threadring {
    static final int RING = 503;

    public static void main(String[] args) throws Exception {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 5000000;
        @SuppressWarnings("unchecked")
        BlockingQueue<Integer>[] queues = new BlockingQueue[RING];
        for (int i = 0; i < RING; i++) queues[i] = new ArrayBlockingQueue<>(1);
        BlockingQueue<Integer> done = new ArrayBlockingQueue<>(1);
        for (int i = 0; i < RING; i++) {
            final int id = i + 1;
            final BlockingQueue<Integer> in = queues[i], out = queues[(i + 1) % RING];
            Thread.ofVirtual().start(() -> {
                try {
                    for (;;) {
                        int t = in.take();
                        if (t == 0) {
                            done.put(id);
                            return;
                        }
                        out.put(t - 1);
                    }
                } catch (InterruptedException e) {
                    return;
                }
            });
        }
        queues[0].put(n);
        System.out.println(done.take());
    }
}
