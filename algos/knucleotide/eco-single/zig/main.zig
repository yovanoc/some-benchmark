// k-nucleotide, eco-single table (SPEC.md, annex A.7), one thread: the sequence THREE is read from
// standard input, each letter converted once to a code 0-3. For each length k, the key of every
// k-mer is recomputed at each position by a loop of k (key * 4 + code, 64 bits) and counted in the
// standard hash table of the language, std.AutoHashMap(u64, u32) with its default hash. Prints the
// frequencies of the 1-mers and 2-mers, then for each of 5 motifs its count and the number of keys
// of its table.

const std = @import("std");

const allocator = std.heap.c_allocator;

const Table = std.AutoHashMap(u64, u32);

fn code(c: u8) u8 {
    return switch (c) {
        'A', 'a' => 0,
        'C', 'c' => 1,
        'G', 'g' => 2,
        'T', 't' => 3,
        else => std.debug.panic("not a nucleotide: {c}", .{c}),
    };
}

fn count(seq: []const u8, k: usize, first: usize, last: usize, table: *Table) !void {
    for (first..last) |i| {
        var key: u64 = 0;
        for (seq[i .. i + k]) |c| key = key * 4 + c;
        const entry = try table.getOrPut(key);
        if (!entry.found_existing) entry.value_ptr.* = 0;
        entry.value_ptr.* += 1;
    }
}

fn tableOf(seq: []const u8, k: usize) !Table {
    var table = Table.init(allocator);
    try count(seq, k, 0, (seq.len + 1) -| k, &table);
    return table;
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

fn frequencies(out: *std.Io.Writer, seq: []const u8, k: usize) !void {
    var table = try tableOf(seq, k);
    defer table.deinit();
    const entries = try allocator.alloc(Entry, table.count());
    defer allocator.free(entries);
    var it = table.iterator();
    var n: usize = 0;
    while (it.next()) |e| : (n += 1) entries[n] = .{ .key = e.key_ptr.*, .count = e.value_ptr.* };
    std.mem.sort(Entry, entries, {}, before);
    const total: f64 = @floatFromInt((seq.len + 1) -| k);
    for (entries) |e| {
        var text: [32]u8 = undefined;
        for (text[0..k], 0..) |*ch, j| ch.* = "ACGT"[@intCast((e.key >> @intCast(2 * (k - 1 - j))) & 3)];
        try out.print("{s} ", .{text[0..k]});
        try writeFixed3(out, 100.0 * @as(f64, @floatFromInt(e.count)) / total);
        try out.writeByte('\n');
    }
    try out.writeByte('\n');
}

fn occurrences(out: *std.Io.Writer, seq: []const u8, motif: []const u8) !void {
    var table = try tableOf(seq, motif.len);
    defer table.deinit();
    var key: u64 = 0;
    for (motif) |c| key = key * 4 + code(c);
    try out.print("{d}\t{s}\t{d}\n", .{ table.get(key) orelse 0, motif, table.count() });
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
    var stdin_buffer: [1 << 16]u8 = undefined;
    var stdin_reader = std.Io.File.stdin().readerStreaming(init.io, &stdin_buffer);
    const seq = try readSequence(try stdin_reader.interface.allocRemaining(allocator, .unlimited));
    var stdout_buffer: [1 << 16]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writerStreaming(init.io, &stdout_buffer);
    const out = &stdout_writer.interface;
    try frequencies(out, seq, 1);
    try frequencies(out, seq, 2);
    for ([_][]const u8{ "GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT" }) |motif| {
        try occurrences(out, seq, motif);
    }
    try out.flush();
}
