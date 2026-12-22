/*
 * Virtual threads benchmark, Java version: virtual threads (JDK 21+).
 * n threads each yield 10 times, sleep 1 ms, then add their index to a sum; main joins them all.
 */
import java.util.concurrent.atomic.AtomicLong;

public class virtualthreads {
    public static void main(String[] args) throws Exception {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 100000;
        AtomicLong sum = new AtomicLong();
        Thread[] threads = new Thread[n];
        for (int i = 0; i < n; i++) {
            final long index = i;
            threads[i] = Thread.ofVirtual().start(() -> {
                for (int k = 0; k < 10; k++) {
                    Thread.yield();
                }
                try {
                    Thread.sleep(1);
                } catch (InterruptedException e) {
                    return;
                }
                sum.addAndGet(index);
            });
        }
        for (Thread t : threads) {
            t.join();
        }
        System.out.println("virtual threads: " + n + ", sum: " + sum.get());
    }
}
