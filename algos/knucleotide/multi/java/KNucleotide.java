// k-nucleotide, multi table (SPEC.md, annex A.7): the algorithm of the single table, whose count of
// each length k is split into T = BENCH_CPU contiguous blocks of positions, one Thread per block
// (created then joined for every k), each counting into its own table; the main thread then adds
// the occupied slots of tables 1..T-1, in slot order, into table 0. The sequence THREE is read from
// standard input, each letter converted once to a code 0-3; the key of every k-mer is recomputed at
// each position by a loop of k (key * 4 + code, 64 bits). The hash table is the one the annex
// imposes, written here: open addressing, long keys and int counts in two arrays (Java has no
// unsigned integers: the keys hold 36 bits, the counts stay below 2^31), capacity 1024 at first,
// multiplicative hash, linear probing, doubled when more than half full. Prints the frequencies of
// the 1-mers and 2-mers, rounded from their exact binary value (BigDecimal, SPEC.md §4.7), then
// for each of 5 motifs its count and the number of keys of its table.

import java.io.IOException;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

public final class KNucleotide {
    /** The hash table of the annex. A slot is empty when its count is 0: every key held has been
     *  counted at least once. */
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
            size++;
            if (size * 2 > mask + 1) {
                // more than half full: double, reinsert every entry in slot order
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
    }

    record Entry(long key, int count) {}

    static byte code(byte c) {
        switch (c) {
            case 'A': case 'a': return 0;
            case 'C': case 'c': return 1;
            case 'G': case 'g': return 2;
            case 'T': case 't': return 3;
            default: throw new IllegalArgumentException("not a nucleotide: " + (char) c);
        }
    }

    static void count(byte[] seq, int k, int first, int last, Table table) {
        for (int i = first; i < last; i++) {
            long key = 0;
            for (int j = i; j < i + k; j++) key = key * 4 + seq[j];
            table.add(key, 1);
        }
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

    static Table tableOf(byte[] seq, int k, int nt) throws InterruptedException {
        long positions = Math.max(seq.length - k + 1, 0);
        Table[] tables = new Table[nt];
        Thread[] threads = new Thread[nt];
        for (int t = 0; t < nt; t++) {
            int b = t, first = (int) (positions * t / nt), last = (int) (positions * (t + 1) / nt);
            threads[t] = new Thread(() -> {
                Table table = new Table(10);
                count(seq, k, first, last, table);
                tables[b] = table;
            });
            threads[t].start();
        }
        for (Thread thread : threads) thread.join();
        for (int t = 1; t < nt; t++) {
            Table other = tables[t];
            for (int j = 0; j < other.counts.length; j++)
                if (other.counts[j] != 0) tables[0].add(other.keys[j], other.counts[j]);
        }
        return tables[0];
    }

    static void frequencies(StringBuilder out, byte[] seq, int k, int nt) throws InterruptedException {
        Table table = tableOf(seq, k, nt);
        List<Entry> entries = new ArrayList<>(table.size);
        for (int j = 0; j < table.counts.length; j++)
            if (table.counts[j] != 0) entries.add(new Entry(table.keys[j], table.counts[j]));
        entries.sort((a, b) -> a.count() != b.count()
                ? Integer.compare(b.count(), a.count()) : Long.compare(a.key(), b.key()));
        double total = Math.max(seq.length - k + 1, 0);
        for (Entry e : entries) {
            for (int j = 0; j < k; j++) out.append("ACGT".charAt((int) ((e.key() >> (2 * (k - 1 - j))) & 3)));
            // Formatter would round the text of Double.toString, a double rounding (SPEC.md §4.7).
            BigDecimal percent = new BigDecimal(100.0 * e.count() / total).setScale(3, RoundingMode.HALF_EVEN);
            out.append(' ').append(percent.toPlainString()).append('\n');
        }
        out.append('\n');
    }

    static void occurrences(StringBuilder out, byte[] seq, String motif, int nt) throws InterruptedException {
        Table table = tableOf(seq, motif.length(), nt);
        long key = 0;
        for (int j = 0; j < motif.length(); j++) key = key * 4 + code((byte) motif.charAt(j));
        out.append(table.get(key)).append('\t').append(motif).append('\t').append(table.size).append('\n');
    }

    static final byte[] THREE = {'>', 'T', 'H', 'R', 'E', 'E'};

    /** The lines after the one that starts with ">THREE", up to the next '>' line, as codes 0-3. */
    static byte[] readSequence() throws IOException {
        byte[] input = System.in.readAllBytes();
        byte[] seq = new byte[input.length];
        int len = 0;
        boolean inside = false;
        for (int start = 0, end; start < input.length; start = end + 1) {
            end = start;
            while (end < input.length && input[end] != '\n') end++;
            if (input[start] == '>') {
                if (inside) break;
                inside = end - start >= THREE.length && Arrays.equals(input, start, start + THREE.length, THREE, 0, THREE.length);
            } else if (inside) {
                for (int i = start; i < end; i++) seq[len++] = code(input[i]);
            }
        }
        return Arrays.copyOf(seq, len);
    }

    public static void main(String[] args) throws IOException, InterruptedException {
        int nt = threads();
        byte[] seq = readSequence();
        StringBuilder out = new StringBuilder();
        frequencies(out, seq, 1, nt);
        frequencies(out, seq, 2, nt);
        for (String motif : new String[] {"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"})
            occurrences(out, seq, motif, nt);
        System.out.print(out);
        System.out.flush();
    }
}
