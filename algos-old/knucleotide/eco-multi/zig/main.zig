// k-nucleotide, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the single-thread algorithm, whose count of each length k is split into
// BENCH_CPU contiguous runs of positions, one thread per run (created then joined for every k),
// each counting into its own hash table; the main thread then adds the tables together.
// (std.AutoHashMap(u64, u32)).

const std = @import("std");

const Table = std.AutoHashMap(u64, u32);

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
        const entry = try table.getOrPut(key);
        if (!entry.found_existing) entry.value_ptr.* = 0;
        entry.value_ptr.* += 1;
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
    const allocator = std.heap.c_allocator;
    const nt = try benchCpu();
    const tables = try allocator.alloc(Table, nt);
    defer allocator.free(tables);
    const running = try allocator.alloc(std.Thread, nt);
    defer allocator.free(running);
    for (tables, running, 0..) |*table, *t, i| {
        table.* = Table.init(allocator);
        t.* = try std.Thread.spawn(.{}, run, .{ seq, k, positions * i / nt, positions * (i + 1) / nt, table });
    }
    for (running) |t| t.join();
    for (tables[1..]) |*other| {
        var it = other.iterator();
        while (it.next()) |e| {
            const entry = try tables[0].getOrPut(e.key_ptr.*);
            if (!entry.found_existing) entry.value_ptr.* = 0;
            entry.value_ptr.* += e.value_ptr.*;
        }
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
    var entries: std.ArrayList(Entry) = .empty;
    defer entries.deinit(std.heap.c_allocator);
    var it = table.iterator();
    while (it.next()) |e| try entries.append(std.heap.c_allocator, .{ .key = e.key_ptr.*, .count = e.value_ptr.* });
    std.mem.sort(Entry, entries.items, {}, before);
    const total: f64 = @floatFromInt(seq.len - k + 1);
    for (entries.items) |e| {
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
    try out.print("{d}\t{s}\n", .{ table.get(key) orelse 0, motif });
}

pub fn main(init: std.process.Init) !void {
    var stdin_buffer: [1 << 16]u8 = undefined;
    var stdin_reader = std.Io.File.stdin().readerStreaming(init.io, &stdin_buffer);
    const input = try stdin_reader.interface.allocRemaining(std.heap.c_allocator, .unlimited);
    const seq = try std.heap.c_allocator.alloc(u8, input.len);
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
