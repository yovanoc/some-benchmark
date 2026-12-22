// k-nucleotide, opt table (SPEC.md, section 5.4 and annex A.7): the algorithm and the hash table of
// the single table, with family 1 of section 5.4, standard threads with a free split: the positions
// of each of the 7 tables (the frequencies of k = 1 and 2, then the 5 motifs) are cut into
// BENCH_CPU contiguous blocks, each counted into its own table. BENCH_CPU threads take the
// 7 x BENCH_CPU blocks one by one from an atomic counter, the largest k first. The thread that
// finishes the last block of a table adds the occupied slots of its blocks 1..BENCH_CPU-1, in slot
// order, into block 0 (as the multi table does) and writes its lines into its own buffer, while
// the other threads go on counting; the buffers are printed in order at the end. No other family
// helps Java here: it has neither constant generics to specialize the loop of k (family 2), nor
// value types, inlining control or aliasing annotations (families 3 to 5), nor a standard arena
// (family 7), and the table already holds its keys and counts in arrays of primitives, unboxed
// (family 6).
// The sequence THREE is read from standard input, each letter converted once to a code 0-3; the
// key of every k-mer is recomputed at each position by a loop of k (key * 4 + code, 64 bits). The
// hash table is the one the annex imposes, written here: open addressing, long keys and int counts
// in two arrays (Java has no unsigned integers: the keys hold 36 bits, the counts stay below
// 2^31), capacity 1024 at first, multiplicative hash, linear probing, doubled when more than half
// full. The frequencies are rounded from their exact binary value (BigDecimal, SPEC.md §4.7).

import java.io.IOException;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicIntegerArray;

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

    static void frequencies(StringBuilder out, Table table, int length, int k) {
        List<Entry> entries = new ArrayList<>(table.size);
        for (int j = 0; j < table.counts.length; j++)
            if (table.counts[j] != 0) entries.add(new Entry(table.keys[j], table.counts[j]));
        entries.sort((a, b) -> a.count() != b.count()
                ? Integer.compare(b.count(), a.count()) : Long.compare(a.key(), b.key()));
        double total = Math.max(length - k + 1, 0);
        for (Entry e : entries) {
            for (int j = 0; j < k; j++) out.append("ACGT".charAt((int) ((e.key() >> (2 * (k - 1 - j))) & 3)));
            // Formatter would round the text of Double.toString, a double rounding (SPEC.md §4.7).
            BigDecimal percent = new BigDecimal(100.0 * e.count() / total).setScale(3, RoundingMode.HALF_EVEN);
            out.append(' ').append(percent.toPlainString()).append('\n');
        }
        out.append('\n');
    }

    static void occurrences(StringBuilder out, Table table, String motif) {
        long key = 0;
        for (int j = 0; j < motif.length(); j++) key = key * 4 + code((byte) motif.charAt(j));
        out.append(table.get(key)).append('\t').append(motif).append('\t').append(table.size).append('\n');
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

    /** The 7 tables in output order, with their length k. */
    static final String[] MOTIFS = {"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"};
    static final int[] TASK_K = {1, 2, 3, 4, 6, 12, 18};

    /** The lines of the 7 tables, in output order. */
    static StringBuilder[] run(byte[] seq, int nt) throws InterruptedException {
        // Block b of table task is blocks[task * nt + b], until the last block of the table merges them.
        Table[] blocks = new Table[7 * nt];
        AtomicIntegerArray left = new AtomicIntegerArray(7);
        for (int task = 0; task < 7; task++) left.set(task, nt);
        StringBuilder[] texts = new StringBuilder[7];
        AtomicInteger next = new AtomicInteger();
        Thread[] threads = new Thread[nt];
        for (int t = 0; t < nt; t++) {
            threads[t] = new Thread(() -> {
                for (int n; (n = next.getAndIncrement()) < 7 * nt;) {
                    int task = 6 - n / nt, b = n % nt, k = TASK_K[task];
                    long positions = Math.max(seq.length - k + 1, 0);
                    Table table = new Table(10);
                    count(seq, k, (int) (positions * b / nt), (int) (positions * (b + 1) / nt), table);
                    blocks[task * nt + b] = table;
                    // The thread whose decrement reaches 0 sees the tables stored by the others.
                    if (left.decrementAndGet(task) > 0) continue;
                    table = blocks[task * nt];
                    for (int o = 1; o < nt; o++) {
                        Table other = blocks[task * nt + o];
                        for (int j = 0; j < other.counts.length; j++)
                            if (other.counts[j] != 0) table.add(other.keys[j], other.counts[j]);
                    }
                    StringBuilder out = new StringBuilder();
                    if (task < 2) frequencies(out, table, seq.length, k);
                    else occurrences(out, table, MOTIFS[task - 2]);
                    texts[task] = out;
                }
            });
            threads[t].start();
        }
        for (Thread thread : threads) thread.join();
        return texts;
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
        for (StringBuilder text : run(seq, nt)) out.append(text);
        System.out.print(out);
        System.out.flush();
    }
}
