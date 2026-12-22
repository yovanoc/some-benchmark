// k-nucleotide, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the single-thread algorithm, whose count of each length k is split into
// BENCH_CPU contiguous runs of positions, one thread per run (created then joined for every k),
// each counting into its own hash table; the main thread then adds the tables together.
// The hash table is the one single/README.md imposes, written here: open addressing, long keys and
// int counts in two arrays, power-of-two capacity (1024 at first), multiplicative hash, linear
// probing, doubled when more than half full.

import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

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

    static Table tableOf(byte[] seq, int len, int k) {
        int positions = Math.max(len - k + 1, 0), nt = threads();
        Table[] tables = new Table[nt];
        Thread[] running = new Thread[nt];
        for (int t = 0; t < nt; t++) {
            int slot = t, first = (int) ((long) positions * t / nt), last = (int) ((long) positions * (t + 1) / nt);
            tables[t] = new Table(10);
            running[t] = new Thread(() -> count(seq, k, first, last, tables[slot]));
            running[t].start();
        }
        for (Thread t : running) {
            try {
                t.join();
            } catch (InterruptedException e) {
                throw new RuntimeException(e);
            }
        }
        for (int t = 1; t < nt; t++) tables[0].addAll(tables[t]);
        return tables[0];
    }

    static void frequencies(StringBuilder out, byte[] seq, int len, int k) {
        Table table = tableOf(seq, len, k);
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

    static void occurrences(StringBuilder out, byte[] seq, int len, String motif) {
        Table table = tableOf(seq, len, motif.length());
        long key = 0;
        for (int j = 0; j < motif.length(); j++) key = key * 4 + code((byte) motif.charAt(j));
        out.append(table.get(key)).append('\t').append(motif).append('\n');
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
        frequencies(out, seq, len, 1);
        frequencies(out, seq, len, 2);
        for (String motif : new String[] {"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"})
            occurrences(out, seq, len, motif);
        System.out.print(out);
        System.out.flush();
    }
}
