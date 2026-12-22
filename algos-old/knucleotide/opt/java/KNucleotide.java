// k-nucleotide, optimized table (see SPEC.md, section 5.4): the plain algorithm of the single-thread table
// (single/README.md) on standard threads with a free split. The positions of each of the 7 tasks
// (2 frequency tables, 5 motifs) are cut into BENCH_CPU blocks, each counted into its own table;
// all 7 x BENCH_CPU blocks are taken one by one from an atomic counter, the largest k first. Then
// the 7 tasks are taken one by one, the largest k first: each adds its block tables into a
// complete table and writes its lines into its own buffer, printed in order.
// The hash table is the one single/README.md imposes, written here: open addressing, long keys and
// int counts in two arrays, power-of-two capacity (1024 at first), multiplicative hash, linear
// probing, doubled when more than half full.

import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.atomic.AtomicInteger;

public final class KNucleotide {
    /** The hash table single/README.md imposes. A slot is empty when its count is 0: every key held
     *  has been counted at least once. Counts are uint32 in the README: int here, never above 2^31. */
    static final class Table {
        long[] keys;
        int[] counts;
        int bits, size;

        Table(int bits) {
            this.bits = bits;
            keys = new long[1 << bits];
            counts = new int[1 << bits];
        }

        int slot(long key) {
            return (int) ((key * 0x9E3779B97F4A7C15L) >>> (64 - bits));
        }

        void add(long key, int n) {
            int mask = counts.length - 1, i = slot(key);
            while (counts[i] != 0) {
                if (keys[i] == key) {
                    counts[i] += n;
                    return;
                }
                i = (i + 1) & mask;
            }
            keys[i] = key;
            counts[i] = n;
            if (++size * 2 > mask + 1) { // more than half full: double, reinsert every entry
                long[] oldKeys = keys;
                int[] oldCounts = counts;
                bits++;
                size = 0;
                keys = new long[1 << bits];
                counts = new int[1 << bits];
                for (int j = 0; j < oldCounts.length; j++) if (oldCounts[j] != 0) add(oldKeys[j], oldCounts[j]);
            }
        }

        int get(long key) {
            int mask = counts.length - 1;
            for (int i = slot(key); counts[i] != 0; i = (i + 1) & mask) if (keys[i] == key) return counts[i];
            return 0;
        }

        void addAll(Table other) {
            for (int j = 0; j < other.counts.length; j++) if (other.counts[j] != 0) add(other.keys[j], other.counts[j]);
        }
    }

    record Entry(long key, int count) {}

    static long code(byte c) {
        switch (c) {
            case 'A': return 0;
            case 'C': return 1;
            case 'G': return 2;
            default: return 3;
        }
    }

    static void count(byte[] seq, int k, int first, int last, Table table) {
        for (int i = first; i < last; i++) {
            long key = 0;
            for (int j = 0; j < k; j++) key = key * 4 + code(seq[i + j]);
            table.add(key, 1);
        }
    }

    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
        }
        return Runtime.getRuntime().availableProcessors();
    }

    static void frequencies(StringBuilder out, Table table, int len, int k) {
        List<Entry> entries = new ArrayList<>(table.size);
        for (int j = 0; j < table.counts.length; j++)
            if (table.counts[j] != 0) entries.add(new Entry(table.keys[j], table.counts[j]));
        entries.sort((a, b) -> a.count() != b.count()
                ? Integer.compare(b.count(), a.count()) : Long.compare(a.key(), b.key()));
        double total = len - k + 1;
        for (Entry e : entries) {
            StringBuilder text = new StringBuilder();
            for (int j = 0; j < k; j++) text.append("ACGT".charAt((int) ((e.key() >> (2 * (k - 1 - j))) & 3)));
            out.append(String.format(Locale.ROOT, "%s %.3f\n", text, 100.0 * e.count() / total));
        }
        out.append('\n');
    }

    static void occurrences(StringBuilder out, Table table, String motif) {
        long key = 0;
        for (int j = 0; j < motif.length(); j++) key = key * 4 + code((byte) motif.charAt(j));
        out.append(table.get(key)).append('\t').append(motif).append('\n');
    }

    // The 7 tasks in output order, with their length k; taken from the largest k down.
    static final String[] MOTIFS = {"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"};
    static final int[] TASK_K = {1, 2, 3, 4, 6, 12, 18};

    static void runThreads(int n, Runnable body) {
        Thread[] running = new Thread[n];
        for (int t = 0; t < n; t++) (running[t] = new Thread(body)).start();
        for (Thread t : running) {
            try {
                t.join();
            } catch (InterruptedException e) {
                throw new RuntimeException(e);
            }
        }
    }

    static StringBuilder[] run(byte[] seq, int len) {
        int nt = threads();
        Table[] blocks = new Table[7 * nt]; // blocks[task * nt + b]
        AtomicInteger nextBlock = new AtomicInteger();
        runThreads(nt, () -> {
            for (int n; (n = nextBlock.getAndIncrement()) < 7 * nt;) {
                int task = 6 - n / nt, b = n % nt, k = TASK_K[task];
                long positions = Math.max(len - k + 1, 0);
                Table table = new Table(10);
                count(seq, k, (int) (positions * b / nt), (int) (positions * (b + 1) / nt), table);
                blocks[task * nt + b] = table;
            }
        });
        StringBuilder[] texts = new StringBuilder[7];
        AtomicInteger nextTask = new AtomicInteger();
        runThreads(Math.min(nt, 7), () -> {
            for (int n; (n = nextTask.getAndIncrement()) < 7;) {
                int task = 6 - n;
                Table table = blocks[task * nt];
                for (int b = 1; b < nt; b++) table.addAll(blocks[task * nt + b]);
                StringBuilder out = new StringBuilder();
                if (task < 2) frequencies(out, table, len, TASK_K[task]);
                else occurrences(out, table, MOTIFS[task - 2]);
                texts[task] = out;
            }
        });
        return texts;
    }

    public static void main(String[] args) throws IOException {
        byte[] input = System.in.readAllBytes();
        byte[] seq = new byte[input.length];
        int len = 0;
        boolean inside = false;
        for (int pos = 0; pos < input.length;) {
            int end = pos;
            while (end < input.length && input[end] != '\n') end++;
            if (input[pos] == '>') {
                if (inside) break;
                inside = new String(input, pos, end - pos, java.nio.charset.StandardCharsets.US_ASCII).startsWith(">THREE");
            } else if (inside) {
                for (int i = pos; i < end; i++) seq[len++] = (byte) Character.toUpperCase(input[i]);
            }
            pos = end + 1;
        }
        StringBuilder out = new StringBuilder();
        for (StringBuilder text : run(seq, len)) out.append(text);
        System.out.print(out);
        System.out.flush();
    }
}
