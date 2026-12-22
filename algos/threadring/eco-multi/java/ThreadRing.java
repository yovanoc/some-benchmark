// threadring, eco-multi table (SPEC.md, annex A.14), ecosystem: SPEC.md §6.4 names no light-task
// library for Java, so its standard virtual threads and ArrayBlockingQueue do the work (level 1).
// 503 virtual threads, numbered 1 to 503, linked in a ring by 503 ArrayBlockingQueue of capacity 1.
// Thread i takes from queue i and puts token - 1 into queue i + 1, the last one into the first
// queue; the thread that takes 0 signals its number on a queue of capacity 1 and ends. main puts n
// into the first queue and prints the signaled number. Default runtime: the virtual thread
// scheduler takes its number of carrier threads from the processors the JVM sees
// (-XX:ActiveProcessorCount from BENCH_CPU=1: one), the program does not read BENCH_CPU.

import java.util.concurrent.ArrayBlockingQueue;

public final class ThreadRing {
    static final int RING = 503;

    public static void main(String[] args) throws InterruptedException {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 5000000;
        @SuppressWarnings({"unchecked", "rawtypes"})
        ArrayBlockingQueue<Integer>[] queues = new ArrayBlockingQueue[RING];
        for (int i = 0; i < RING; i++) {
            queues[i] = new ArrayBlockingQueue<>(1);
        }
        ArrayBlockingQueue<Integer> done = new ArrayBlockingQueue<>(1);
        for (int i = 0; i < RING; i++) {
            int id = i + 1;
            ArrayBlockingQueue<Integer> input = queues[i], output = queues[(i + 1) % RING];
            Thread.ofVirtual().start(() -> {
                try {
                    for (;;) {
                        int token = input.take();
                        if (token == 0) {
                            done.put(id);
                            return;
                        }
                        output.put(token - 1);
                    }
                } catch (InterruptedException e) {
                    throw new IllegalStateException(e);
                }
            });
        }
        queues[0].put(n);
        System.out.println(done.take());
    }
}
