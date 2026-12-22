// jsonparse, single-threaded, table eco-single (see eco-single/README.md), Zig version: std.json of
// the standard library, used as its users use it: the text is parsed into the structs of the
// document (std.json.parseFromSlice), then walked.
// Builds the document of n records, writes it once, then parses the text 10 times and walks each
// document; prints the size of the text and the totals of the last walk.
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

// Bytes of the member names of each object.
const document_keys = "count".len + "records".len;
const record_keys = "active".len + "big".len + "id".len + "name".len + "nested".len + "note".len + "scores".len + "tags".len;
const nested_keys = "depth".len;
const depth_keys = "value".len;

const Walk = struct {
    objects: u64 = 0,
    arrays: u64 = 0,
    strings: u64 = 0,
    string_bytes: u64 = 0,
    trues: u64 = 0,
    integers: i64 = 0,
    quarters: i64 = 0,

    fn document(w: *Walk, d: Document) void {
        w.objects += 1;
        w.arrays += 1;
        w.string_bytes += document_keys;
        w.integers +%= d.count;
        for (d.records) |r| {
            w.objects += 3; // the record, nested and depth
            w.arrays += 2; // scores and tags
            w.string_bytes += record_keys + nested_keys + depth_keys;
            w.trues += @intFromBool(r.active);
            w.integers +%= r.big +% r.id +% r.nested.depth.value;
            w.strings += 2 + r.tags.len;
            w.string_bytes += r.name.len + r.note.len;
            for (r.scores) |s| w.quarters += @intFromFloat(s * 4.0);
            for (r.tags) |t| w.string_bytes += t.len;
        }
    }
};

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: u64 = if (args.len > 1) try std.fmt.parseInt(u64, args[1], 10) else 1000;
    const gpa = init.gpa;

    var doc_arena: std.heap.ArenaAllocator = .init(gpa);
    const text = try json.Stringify.valueAlloc(gpa, try build(doc_arena.allocator(), n), .{});
    defer gpa.free(text);
    doc_arena.deinit();

    var last: Walk = .{};
    for (0..10) |_| {
        const document = try json.parseFromSlice(Document, gpa, text, .{});
        defer document.deinit();
        var w: Walk = .{};
        w.document(document.value);
        last = w;
    }

    var buf: [256]u8 = undefined;
    const out = try std.fmt.bufPrint(&buf, "bytes={d} objects={d} arrays={d} strings={d} stringBytes={d} trues={d} integers={d} quarters={d}\n", .{
        text.len, last.objects, last.arrays, last.strings, last.string_bytes, last.trues, last.integers, last.quarters,
    });
    _ = std.c.write(1, out.ptr, out.len);
}
