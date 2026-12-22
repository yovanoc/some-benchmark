// k-nucleotide, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the single-thread algorithm, whose count of each length k is split into
// BENCH_CPU contiguous runs of positions, one thread per run (created then joined for every k),
// each counting into its own hash table; the main thread then adds the tables together.
// The hash table is the one single/README.md imposes, written here: open addressing, u64 keys and u32 counts in two
// arrays, power-of-two capacity (1024 at first), multiplicative hash, linear probing, doubled
// when more than half full.

const std = @import("std");

const allocator = std.heap.c_allocator;

/// A slot is empty when its count is 0: every key held has been counted at least once.
const Table = struct {
    keys: []u64,
    counts: []u32,
    bits: u6,
    size: usize = 0,

    fn init(bits: u6) !Table {
        const counts = try allocator.alloc(u32, @as(usize, 1) << bits);
        @memset(counts, 0);
        return .{ .keys = try allocator.alloc(u64, @as(usize, 1) << bits), .counts = counts, .bits = bits };
    }

    fn deinit(t: *Table) void {
        allocator.free(t.keys);
        allocator.free(t.counts);
    }

    fn slot(t: *const Table, key: u64) usize {
        return @intCast((key *% 0x9E3779B97F4A7C15) >> @intCast(64 - @as(u7, t.bits)));
    }

    fn add(t: *Table, key: u64, n: u32) !void {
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
        if (t.size * 2 > mask + 1) { // more than half full: double, reinsert every entry
            var old = t.*;
            t.* = try Table.init(old.bits + 1);
            for (old.keys, old.counts) |k, c| if (c != 0) try t.add(k, c);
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

fn code(c: u8) u64 {
    return switch (c) {
        'A' => 0,
        'C' => 1,
        'G' => 2,
        else => 3,
    };
}

fn count(seq: []const u8, k: usize, first: usize, last: usize, table: *Table) !void {
    for (first..last) |i| {
        var key: u64 = 0;
        for (0..k) |j| key = key * 4 + code(seq[i + j]);
        try table.add(key, 1);
    }
}

/// BENCH_CPU (benchmark harness) when it holds a positive number, else the processors available.
fn benchCpu() !usize {
    if (std.c.getenv("BENCH_CPU")) |p| {
        const n = std.fmt.parseInt(usize, std.mem.span(p), 10) catch 0;
        if (n > 0) return n;
    }
    return std.Thread.getCpuCount();
}

fn run(seq: []const u8, k: usize, first: usize, last: usize, table: *Table) void {
    count(seq, k, first, last, table) catch @panic("out of memory");
}

fn tableOf(seq: []const u8, k: usize) !Table {
    const positions = if (seq.len >= k) seq.len - k + 1 else 0;
    const nt = try benchCpu();
    const tables = try allocator.alloc(Table, nt);
    defer allocator.free(tables);
    const running = try allocator.alloc(std.Thread, nt);
    defer allocator.free(running);
    for (tables, running, 0..) |*table, *t, i| {
        table.* = try Table.init(10);
        t.* = try std.Thread.spawn(.{}, run, .{ seq, k, positions * i / nt, positions * (i + 1) / nt, table });
    }
    for (running) |t| t.join();
    for (tables[1..]) |*other| {
        for (other.keys, other.counts) |key, c| if (c != 0) try tables[0].add(key, c);
        other.deinit();
    }
    return tables[0];
}

const Entry = struct { key: u64, count: u32 };

fn before(_: void, a: Entry, b: Entry) bool {
    if (a.count != b.count) return a.count > b.count;
    return a.key < b.key;
}

fn frequencies(out: *std.Io.Writer, seq: []const u8, k: usize) !void {
    var table = try tableOf(seq, k);
    defer table.deinit();
    const entries = try allocator.alloc(Entry, table.size);
    defer allocator.free(entries);
    var n: usize = 0;
    for (table.keys, table.counts) |key, c| if (c != 0) {
        entries[n] = .{ .key = key, .count = c };
        n += 1;
    };
    std.mem.sort(Entry, entries, {}, before);
    const total: f64 = @floatFromInt(seq.len - k + 1);
    for (entries) |e| {
        var text: [32]u8 = undefined;
        for (0..k) |j| text[j] = "ACGT"[@intCast((e.key >> @intCast(2 * (k - 1 - j))) & 3)];
        try out.print("{s} {d:.3}\n", .{ text[0..k], 100.0 * @as(f64, @floatFromInt(e.count)) / total });
    }
    try out.writeAll("\n");
}

fn occurrences(out: *std.Io.Writer, seq: []const u8, motif: []const u8) !void {
    var table = try tableOf(seq, motif.len);
    defer table.deinit();
    var key: u64 = 0;
    for (motif) |c| key = key * 4 + code(c);
    try out.print("{d}\t{s}\n", .{ table.get(key), motif });
}

pub fn main(init: std.process.Init) !void {
    var stdin_buffer: [1 << 16]u8 = undefined;
    var stdin_reader = std.Io.File.stdin().readerStreaming(init.io, &stdin_buffer);
    const input = try stdin_reader.interface.allocRemaining(allocator, .unlimited);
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
                seq[len] = std.ascii.toUpper(c);
                len += 1;
            }
        }
    }
    var stdout_buffer: [1 << 16]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writerStreaming(init.io, &stdout_buffer);
    const out = &stdout_writer.interface;
    try frequencies(out, seq[0..len], 1);
    try frequencies(out, seq[0..len], 2);
    for ([_][]const u8{ "GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT" }) |motif| try occurrences(out, seq[0..len], motif);
    try out.flush();
}
