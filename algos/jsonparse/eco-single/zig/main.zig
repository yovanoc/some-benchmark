// jsonparse, table eco-single (SPEC.md, annex A.5), Zig: std.json (§6.4), used as its users use it:
// typed deserialization (std.json.parseFromSlice) into the types of the document, strings copied
// out of the text (.allocate = .alloc_always), std.heap.c_allocator underneath. Builds the document
// of n records and writes it once with std.json.Stringify (minified by default), then 10 times:
// parses the text into a new Document, walks its fields in document order (the name of a member
// is that of its field) and frees it. Prints the length of the text and the counters summed over
// the 10 walks.
const std = @import("std");

const a = std.heap.c_allocator;

// The document; std.json writes the fields in this order, the alphabetical one.
const Document = struct { count: i64, records: []Record };
const Record = struct {
    active: bool,
    big: i64,
    id: i64,
    name: []const u8,
    nested: Nested,
    note: []const u8,
    scores: []f64,
    tags: [][]const u8,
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
    fn record(g: *Gen, arena: std.mem.Allocator, i: u64) !Record {
        const active = g.next() % 2 == 0;
        const big = @as(i64, @intCast(g.next() % 1000000007)) * 1000;
        const name = try std.fmt.allocPrint(arena, "user-{d}", .{g.next() % 1000000});
        const note = if (i % 16 == 0) "line\n\"quoted\"\\end" else try std.fmt.allocPrint(arena, "note {d}", .{i});
        const scores = try arena.alloc(f64, 4);
        for (scores) |*s| s.* = @as(f64, @floatFromInt(2 * (g.next() % 200000) + 1)) / 4.0;
        const tags = try arena.alloc([]const u8, g.next() % 4);
        for (tags) |*t| t.* = try std.fmt.allocPrint(arena, "t{d}", .{g.next() % 50});
        return .{
            .active = active,
            .big = big,
            .id = @intCast(i),
            .name = name,
            .nested = .{ .depth = .{ .value = @intCast(i % 1000) } },
            .note = note,
            .scores = scores,
            .tags = tags,
        };
    }
};

fn build(arena: std.mem.Allocator, n: u64) !Document {
    var g: Gen = .{ .state = 42 };
    const records = try arena.alloc(Record, n);
    for (records, 0..) |*r, i| r.* = try g.record(arena, i);
    return .{ .count = @intCast(n), .records = records };
}

const Counters = struct {
    objects: u64 = 0,
    arrays: u64 = 0,
    strings: u64 = 0,
    string_bytes: u64 = 0,
    trues: u64 = 0,
    integers: i64 = 0,
    quarters: i64 = 0,

    /// A value of the document: a struct is an object whose members are its fields in document
    /// order, the name of a member that of its field; a slice of bytes is a string, another
    /// slice an array.
    fn visit(c: *Counters, v: anytype) void {
        const T = @TypeOf(v);
        switch (@typeInfo(T)) {
            .@"struct" => |s| {
                c.objects += 1;
                inline for (s.field_names) |name| {
                    c.string_bytes += name.len;
                    c.visit(@field(v, name));
                }
            },
            .pointer => if (T == []const u8) {
                c.strings += 1;
                c.string_bytes += v.len;
            } else {
                c.arrays += 1;
                for (v) |e| c.visit(e);
            },
            .int => c.integers += v,
            .float => c.quarters += @intFromFloat(v * 4.0), // truncates toward zero
            .bool => if (v) {
                c.trues += 1;
            },
            else => @compileError("not a type of the document: " ++ @typeName(T)),
        }
    }
};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator(); // the arguments and the built document, kept to the end
    const args = try init.minimal.args.toSlice(arena);
    const n: u64 = if (args.len > 1) try std.fmt.parseInt(u64, args[1], 10) else 1000;
    const text = try std.json.Stringify.valueAlloc(a, try build(arena, n), .{});
    defer a.free(text);
    var c: Counters = .{};
    for (0..10) |_| {
        const document = try std.json.parseFromSlice(Document, a, text, .{ .allocate = .alloc_always });
        defer document.deinit();
        c.visit(document.value);
    }
    var buf: [256]u8 = undefined;
    const out = try std.fmt.bufPrint(&buf, "bytes={d} objects={d} arrays={d} strings={d} stringBytes={d} trues={d} integers={d} quarters={d}\n", .{
        10 * text.len, // the bytes of the 10 analyses
        c.objects,
        c.arrays,
        c.strings,
        c.string_bytes,
        c.trues,
        c.integers,
        c.quarters,
    });
    try std.Io.File.stdout().writeStreamingAll(init.io, out);
}
