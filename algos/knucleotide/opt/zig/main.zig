// k-nucleotide, opt table (SPEC.md, section 5.4 and annex A.7): the algorithm and the hash table of
// the single table, with two families of section 5.4.
// - Family 1, standard threads with a free split: the positions of each of the 7 tables (the
//   frequencies of k = 1 and 2, then the 5 motifs) are cut into BENCH_CPU contiguous blocks, each
//   counted into its own table. BENCH_CPU threads (std.Thread) take the 7 x BENCH_CPU blocks one
//   by one from an atomic counter, the largest k first. The thread that finishes the last block of
//   a table adds the occupied slots of its blocks 1..BENCH_CPU-1, in slot order, into block 0 (as
//   the multi table does), while the other threads go on counting; the main thread then prints the
//   7 tables in order.
// - Family 2: k is comptime-known in the counting loop (inline switch prongs), so that the
//   compiler specializes the loop of k of each table.
// The sequence THREE is read from standard input, each letter converted once to a code 0-3; the
// key of every k-mer is recomputed at each position by a loop of k (key * 4 + code, 64 bits). The
// hash table is the one the annex imposes, written here: open addressing, u64 keys and u32 counts
// in two arrays, capacity 1024 at first, multiplicative hash, linear probing, doubled when more
// than half full.

const std = @import("std");

const allocator = std.heap.c_allocator;

/// A slot is empty when its count is 0: every key held has been counted at least once.
const Table = struct {
    keys: []u64,
    counts: []u32,
    bits: u6,
    size: usize = 0,

    fn init(bits: u6) !Table {
        const keys = try allocator.alloc(u64, @as(usize, 1) << bits);
        const counts = try allocator.alloc(u32, @as(usize, 1) << bits);
        @memset(counts, 0);
        return .{ .keys = keys, .counts = counts, .bits = bits };
    }

    fn deinit(t: *Table) void {
        allocator.free(t.keys);
        allocator.free(t.counts);
    }

    fn slot(t: *const Table, key: u64) usize {
        return @intCast((key *% 0x9E3779B97F4A7C15) >> @intCast(64 - @as(u7, t.bits)));
    }

    fn add(t: *Table, key: u64, n: u32) std.mem.Allocator.Error!void {
        const mask = t.counts.len - 1;
        var i = t.slot(key);
        while (t.counts[i] != 0) : (i = (i + 1) & mask) {
            if (t.keys[i] == key) {
                t.counts[i] += n;
                return;
            }
        }
        t.keys[i] = key;
        t.counts[i] = n;
        t.size += 1;
        if (t.size * 2 > mask + 1) { // more than half full: double, reinsert every entry in slot order
            var old = t.*;
            t.* = try Table.init(old.bits + 1);
            for (old.keys, old.counts) |k, c| {
                if (c != 0) try t.add(k, c);
            }
            old.deinit();
        }
    }

    fn get(t: *const Table, key: u64) u32 {
        const mask = t.counts.len - 1;
        var i = t.slot(key);
        while (t.counts[i] != 0) : (i = (i + 1) & mask) {
            if (t.keys[i] == key) return t.counts[i];
        }
        return 0;
    }
};

fn code(c: u8) u8 {
    return switch (c) {
        'A', 'a' => 0,
        'C', 'c' => 1,
        'G', 'g' => 2,
        'T', 't' => 3,
        else => std.debug.panic("not a nucleotide: {c}", .{c}),
    };
}

fn countK(comptime k: usize, seq: []const u8, first: usize, last: usize, table: *Table) !void {
    for (first..last) |i| {
        var key: u64 = 0;
        for (seq[i..][0..k]) |c| key = key * 4 + c;
        try table.add(key, 1);
    }
}

fn count(seq: []const u8, k: usize, first: usize, last: usize, table: *Table) !void {
    switch (k) {
        inline 1, 2, 3, 4, 6, 12, 18 => |ck| try countK(ck, seq, first, last, table),
        else => unreachable,
    }
}

/// Writes x (>= 0) with 3 decimals, rounded to nearest from its exact binary value, ties to even,
/// as printf of the glibc (SPEC.md, section 4, point 7). {d:.3} would round the shortest decimal
/// text of x half up instead, a double rounding: 1.0005 (1.000499...) would print 1.001.
fn writeFixed3(out: *std.Io.Writer, x: f64) !void {
    const bits: u64 = @bitCast(x);
    const biased: u32 = @intCast(bits >> 52);
    const fraction: u128 = bits & ((1 << 52) - 1);
    const m = if (biased == 0) fraction else fraction | (1 << 52); // x = m * 2^-s exactly
    const s: u32 = 1075 - @max(biased, 1);
    const scaled = m * 1000;
    var q: u128 = 0; // x * 1000, rounded
    if (s < 128) {
        const shift: u7 = @intCast(s);
        q = scaled >> shift;
        const r = scaled - (q << shift);
        const half = @as(u128, 1) << (shift - 1);
        if (r > half or (r == half and q % 2 == 1)) q += 1;
    }
    try out.print("{d}.{d:0>3}", .{ q / 1000, q % 1000 });
}

test writeFixed3 {
    var buf: [64]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    for ([_]f64{ 0.0625, 2.1875, 0.0005, 1.0005, 99.9995, 100.0 }) |x| {
        try writeFixed3(&w, x);
        try w.writeByte(' ');
    }
    try std.testing.expectEqualStrings("0.062 2.188 0.001 1.000 99.999 100.000 ", w.buffered());
}

const Entry = struct { key: u64, count: u32 };

/// By count, decreasing, then by key, increasing (the alphabetical order of the k-mers).
fn before(_: void, a: Entry, b: Entry) bool {
    if (a.count != b.count) return a.count > b.count;
    return a.key < b.key;
}

fn frequencies(out: *std.Io.Writer, table: *const Table, len: usize, k: usize) !void {
    const entries = try allocator.alloc(Entry, table.size);
    defer allocator.free(entries);
    var n: usize = 0;
    for (table.keys, table.counts) |key, c| {
        if (c != 0) {
            entries[n] = .{ .key = key, .count = c };
            n += 1;
        }
    }
    std.mem.sort(Entry, entries, {}, before);
    const total: f64 = @floatFromInt((len + 1) -| k);
    for (entries) |e| {
        var text: [32]u8 = undefined;
        for (text[0..k], 0..) |*ch, j| ch.* = "ACGT"[@intCast((e.key >> @intCast(2 * (k - 1 - j))) & 3)];
        try out.print("{s} ", .{text[0..k]});
        try writeFixed3(out, 100.0 * @as(f64, @floatFromInt(e.count)) / total);
        try out.writeByte('\n');
    }
    try out.writeByte('\n');
}

fn occurrences(out: *std.Io.Writer, table: *const Table, motif: []const u8) !void {
    var key: u64 = 0;
    for (motif) |c| key = key * 4 + code(c);
    try out.print("{d}\t{s}\t{d}\n", .{ table.get(key), motif, table.size });
}

/// The 7 tables in output order, with their length k.
const motifs = [_][]const u8{ "GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT" };
const task_k = [7]usize{ 1, 2, 3, 4, 6, 12, 18 };

const Shared = struct {
    seq: []const u8,
    nt: usize,
    /// Block b of table task: blocks[task * nt + b]; the last block of a table merges them into block 0.
    blocks: []Table,
    /// The blocks of each table not counted yet.
    left: [7]std.atomic.Value(usize),
    /// The next block to count, in the order: largest k first.
    next: std.atomic.Value(usize) = .init(0),
};

fn worker(s: *Shared) void {
    work(s) catch @panic("out of memory");
}

fn work(s: *Shared) !void {
    const nt = s.nt;
    while (true) {
        const n = s.next.fetchAdd(1, .monotonic);
        if (n >= 7 * nt) return;
        const task = 6 - n / nt;
        const b = n % nt;
        const k = task_k[task];
        const positions = (s.seq.len + 1) -| k;
        const table = &s.blocks[task * nt + b];
        table.* = try Table.init(10);
        try count(s.seq, k, positions * b / nt, positions * (b + 1) / nt, table);
        // acq_rel: the thread of the last block sees the tables stored by the others.
        if (s.left[task].fetchSub(1, .acq_rel) > 1) continue;
        const merged = &s.blocks[task * nt];
        for (s.blocks[task * nt + 1 .. (task + 1) * nt]) |*other| {
            for (other.keys, other.counts) |key, c| {
                if (c != 0) try merged.add(key, c);
            }
            other.deinit();
        }
    }
}

/// BENCH_CPU when it holds a positive number, else the number of logical processors.
fn threads(environ: *const std.process.Environ.Map) !usize {
    if (environ.get("BENCH_CPU")) |v| {
        const n = std.fmt.parseInt(usize, v, 10) catch 0;
        if (n > 0) return n;
    }
    return std.Thread.getCpuCount();
}

/// The lines after the one that starts with ">THREE", up to the next '>' line, as codes 0-3.
fn readSequence(input: []const u8) ![]u8 {
    const seq = try allocator.alloc(u8, input.len);
    var len: usize = 0;
    var inside = false;
    var lines = std.mem.splitScalar(u8, input, '\n');
    while (lines.next()) |line| {
        if (line.len > 0 and line[0] == '>') {
            if (inside) break;
            inside = std.mem.startsWith(u8, line, ">THREE");
        } else if (inside) {
            for (line) |c| {
                seq[len] = code(c);
                len += 1;
            }
        }
    }
    return seq[0..len];
}

pub fn main(init: std.process.Init) !void {
    const nt = try threads(init.environ_map);
    var stdin_buffer: [1 << 16]u8 = undefined;
    var stdin_reader = std.Io.File.stdin().readerStreaming(init.io, &stdin_buffer);
    const seq = try readSequence(try stdin_reader.interface.allocRemaining(allocator, .unlimited));
    var shared: Shared = .{ .seq = seq, .nt = nt, .blocks = try allocator.alloc(Table, 7 * nt), .left = undefined };
    for (&shared.left) |*left| left.* = .init(nt);
    const running = try allocator.alloc(std.Thread, nt);
    for (running) |*thread| thread.* = try std.Thread.spawn(.{}, worker, .{&shared});
    for (running) |thread| thread.join();
    var stdout_buffer: [1 << 16]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writerStreaming(init.io, &stdout_buffer);
    const out = &stdout_writer.interface;
    for (0..7) |task| {
        const table = &shared.blocks[task * nt];
        if (task < 2) try frequencies(out, table, seq.len, task_k[task]) else try occurrences(out, table, motifs[task - 2]);
        table.deinit();
    }
    try out.flush();
}
