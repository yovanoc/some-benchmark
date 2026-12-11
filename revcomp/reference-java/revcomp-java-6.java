/*
 * The Computer Language Benchmarks Game
 * https://salsa.debian.org/benchmarksgame-team/benchmarksgame/

 * contributed by Jon Edvardsson
 * added parallel processing to the original
 * program by Anthony Donnefort and Enotus.
 */

import java.io.IOException;
import java.util.Arrays;
import java.util.LinkedList;
import java.util.List;
import java.util.concurrent.ForkJoinPool;
import java.util.concurrent.RecursiveAction;

public final class revcomp {

    /** BENCH_CPU (benchmark harness) when it holds a positive number, else the available processors. */
    static int benchCpu() {
        try {
            int n = Integer.parseInt(System.getenv().getOrDefault("BENCH_CPU", "").trim());
            if (n > 0) return n;
        } catch (NumberFormatException e) {
        }
        return Runtime.getRuntime().availableProcessors();
    }

    static final ForkJoinPool fjPool = new ForkJoinPool(benchCpu());

    static final byte[] map = new byte[128];

    static {
        String[] mm = {"ACBDGHK\nMNSRUTWVYacbdghkmnsrutwvy",
                       "TGVHCDM\nKNSYAAWBRTGVHCDMKNSYAAWBR"};
        for (int i = 0; i < mm[0].length(); i++)
            map[mm[0].charAt(i)] = (byte) mm[1].charAt(i);
    }

    private static class Reverse extends RecursiveAction {
        private byte[] buf;
        private int begin;
        private int end;

        public Reverse(byte[] buf, int begin, int end) {
            this.buf = buf;
            this.begin = begin;
            this.end = end;
        }

        protected void compute() {
            byte[] buf = this.buf;
            int begin = this.begin;
            int end = this.end;

            while (begin < end) {
                if (buf[begin] == '\n') {
                    ++begin;
                    continue;
                }
                if (buf[end] == '\n') {
                    --end;
                    continue;
                }
                byte bb = buf[begin];
                buf[begin++] = buf[end];
                buf[end--] = bb;
            }
        }
    }

    private static byte[] readInput() throws IOException {
        int estimate = System.in.available();
        if (estimate == 0)
            return System.in.readAllBytes();

        // Keep the single allocation for regular-file input, but do not assume the estimate is EOF.
        byte[] buf = new byte[estimate];
        int size = System.in.readNBytes(buf, 0, estimate);
        if (size < estimate)
            return Arrays.copyOf(buf, size);
        int next = System.in.read();
        if (next == -1)
            return buf;

        byte[] rest = System.in.readAllBytes();
        byte[] all = Arrays.copyOf(buf, Math.addExact(Math.addExact(estimate, 1), rest.length));
        all[estimate] = (byte) next;
        System.arraycopy(rest, 0, all, estimate + 1, rest.length);
        return all;
    }

    public static void main(String[] args) throws IOException, InterruptedException {
        final byte[] buf = readInput();
        List<Reverse> tasks = new LinkedList<Reverse>();

        for (int i = 0; i < buf.length; ) {
            while (i < buf.length && buf[i++] != '\n') ;
            int data = i;
            while (i < buf.length && buf[i] != '>') {
                buf[i] = map[buf[i]];
                ++i;
            }
            Reverse task = new Reverse(buf, data, i - 1);
            fjPool.execute(task);
            tasks.add(task);
        }
        for (Reverse task : tasks) {
            task.join();
        }

        System.out.write(buf);
    }
}

