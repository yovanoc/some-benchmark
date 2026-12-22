// jsonserialize, single-threaded, table eco-single (see eco-single/README.md), Zig version: std.json
// of the standard library, used as its users use it: the document is built in its structs, then
// written (std.json.Stringify).
// 10 times, builds the document of n records and writes it in compact form; prints the size and
// the CRC-32 (IEEE) of the last text.
const std = @import("std");
const json = std.json;

// The document of n records (eco-single/README.md); std.json writes the fields in this order.
const Depth = struct { value: i64 };
const Nested = struct { depth: Depth };
const Record = struct {
    active: bool,
    big: i64,
    id: i64,
    name: []const u8,
    nested: Nested,
    note: []const u8,
    scores: []const f64,
    tags: []const []const u8,
};
const Document = struct { count: i64, records: []const Record };

const Gen = struct {
    state: u64,

    fn next(g: *Gen) u64 {
        g.state = g.state *% 6364136223846793005 +% 1442695040888963407;
        return g.state >> 33;
    }

    fn record(g: *Gen, a: std.mem.Allocator, i: u64) !Record {
        const active = g.next() % 2 == 0;
        const big = @as(i64, @intCast(g.next() % 1000000007)) * 1000;
        const name = try std.fmt.allocPrint(a, "user-{d}", .{g.next() % 1000000});
        const note = if (i % 16 == 0) "line\n\"quoted\"\\end" else try std.fmt.allocPrint(a, "note {d}", .{i});
        const scores = try a.alloc(f64, 4);
        for (scores) |*s| s.* = @as(f64, @floatFromInt(2 * (g.next() % 200000) + 1)) / 4.0;
        const tags = try a.alloc([]const u8, g.next() % 4);
        for (tags) |*t| t.* = try std.fmt.allocPrint(a, "t{d}", .{g.next() % 50});
        return .{ .active = active, .big = big, .id = @intCast(i), .name = name, .nested = .{ .depth = .{ .value = @intCast(i % 1000) } }, .note = note, .scores = scores, .tags = tags };
    }
};

fn build(a: std.mem.Allocator, n: u64) !Document {
    var g: Gen = .{ .state = 42 };
    const records = try a.alloc(Record, n);
    for (records, 0..) |*r, i| r.* = try g.record(a, i);
    return .{ .count = @intCast(n), .records = records };
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: u64 = if (args.len > 1) try std.fmt.parseInt(u64, args[1], 10) else 1000;
    const gpa = init.gpa;

    var text: []u8 = &.{};
    defer gpa.free(text);
    for (0..10) |_| {
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        const document = try build(arena.allocator(), n);
        gpa.free(text);
        text = try json.Stringify.valueAlloc(gpa, document, .{});
    }

    var buf: [64]u8 = undefined;
    const out = try std.fmt.bufPrint(&buf, "bytes={d} crc32={d}\n", .{ text.len, std.hash.Crc32.hash(text) });
    _ = std.c.write(1, out.ptr, out.len);
}
