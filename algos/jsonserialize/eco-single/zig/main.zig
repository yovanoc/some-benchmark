// jsonserialize, table eco-single (SPEC.md, annex A.6), Zig: std.json (§6.4: the standard library),
// used as its users use it: the document is built in its own types (fields declared in
// alphabetical order, the order std.json writes them), then serialized. 10 times: builds the
// document of n records (generator from state 42) with std.heap.c_allocator, writes it in compact
// form (the default, .minified) with std.json.Stringify.valueAlloc, then frees the values. Prints
// the bytes of the 10 texts and the CRC-32 (IEEE, the single's: hand-written on a 256-entry table)
// of the last one.
const std = @import("std");

/// The default allocation of the language (malloc), as annex A.5 names it for Zig.
const gpa = std.heap.c_allocator;

// The document; std.json writes the fields in this order, the alphabetical one.
const Document = struct { count: i64, records: []Record };

const Record = struct {
    active: bool,
    big: i64,
    id: i64,
    name: []u8,
    nested: Nested,
    note: []u8,
    scores: []f64,
    tags: [][]u8,

    fn free(r: Record) void {
        gpa.free(r.name);
        gpa.free(r.note);
        gpa.free(r.scores);
        for (r.tags) |tag| gpa.free(tag);
        gpa.free(r.tags);
    }
};

const Nested = struct { depth: Depth };

const Depth = struct { value: i64 };

/// state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
const Gen = struct {
    state: u64,

    fn next(g: *Gen) u64 {
        g.state = g.state *% 6364136223846793005 +% 1442695040888963407;
        return g.state >> 33;
    }

    /// Record i, each draw in writing order (the count of tags before the tags).
    fn record(g: *Gen, i: u64) !Record {
        const active = g.next() % 2 == 0;
        const big = @as(i64, @intCast(g.next() % 1000000007)) * 1000;
        const name = try std.fmt.allocPrint(gpa, "user-{d}", .{g.next() % 1000000});
        const note = if (i % 16 == 0) try gpa.dupe(u8, "line\n\"quoted\"\\end") else try std.fmt.allocPrint(gpa, "note {d}", .{i});
        const scores = try gpa.alloc(f64, 4);
        for (scores) |*s| s.* = @as(f64, @floatFromInt(2 * (g.next() % 200000) + 1)) / 4.0;
        const tags = try gpa.alloc([]u8, g.next() % 4);
        for (tags) |*tag| tag.* = try std.fmt.allocPrint(gpa, "t{d}", .{g.next() % 50});
        return .{ .active = active, .big = big, .id = @intCast(i), .name = name, .nested = .{ .depth = .{ .value = @intCast(i % 1000) } }, .note = note, .scores = scores, .tags = tags };
    }
};

fn build(n: u64) !Document {
    var g: Gen = .{ .state = 42 };
    const records = try gpa.alloc(Record, n);
    for (records, 0..) |*r, i| r.* = try g.record(i);
    return .{ .count = @intCast(n), .records = records };
}

fn free(document: Document) void {
    for (document.records) |r| r.free();
    gpa.free(document.records);
}

/// CRC-32 (IEEE): the table of the reflected polynomial 0xEDB88320, then one step per byte.
fn crc32(text: []const u8) u32 {
    var table: [256]u32 = undefined;
    for (&table, 0..) |*entry, k| {
        var c: u32 = @intCast(k);
        for (0..8) |_| c = if (c & 1 != 0) 0xEDB88320 ^ (c >> 1) else c >> 1;
        entry.* = c;
    }
    var crc: u32 = 0xFFFFFFFF;
    for (text) |o| crc = table[(crc ^ o) & 0xFF] ^ (crc >> 8);
    return crc ^ 0xFFFFFFFF;
}

pub fn main(init: std.process.Init.Minimal) !void {
    var args = init.args.iterate();
    _ = args.skip();
    const n: u64 = if (args.next()) |a| try std.fmt.parseInt(u64, a, 10) else 1000;
    var bytes: usize = 0;
    var last: []u8 = &.{};
    defer gpa.free(last);
    for (0..10) |_| {
        const document = try build(n);
        const text = try std.json.Stringify.valueAlloc(gpa, document, .{});
        bytes += text.len;
        gpa.free(last);
        last = text;
        free(document);
    }
    var buf: [64]u8 = undefined;
    const line = try std.fmt.bufPrint(&buf, "bytes={d} crc32={d}\n", .{ bytes, crc32(last) });
    _ = std.c.write(1, line.ptr, line.len);
}
