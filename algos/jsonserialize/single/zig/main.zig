// jsonserialize, table single (SPEC.md, annex A.6), Zig, no library. 10 times: builds the document
// of n records (generator from state 42) as a tree of nodes created one by one with
// std.heap.c_allocator (objects: ArrayList of (key, node) pairs in insertion order, arrays:
// ArrayList of nodes, every list born empty), writes it with a hand-written recursive serializer
// into an ArrayList(u8) born empty (strings escaped by hand, numbers through std.fmt's {d}: for a
// float, the shortest text that reads back the same double, without exponent here), then frees the
// tree. Prints the bytes of the 10 texts and the CRC-32 (IEEE, hand-written on a 256-entry table)
// of the last one.
const std = @import("std");

/// The default allocation of the language (malloc), as annex A.5 names it for Zig.
const gpa = std.heap.c_allocator;

const Pair = struct { key: []const u8, value: *Node };

/// A node, created one by one.
const Node = union(enum) {
    boolean: bool,
    integer: i64,
    float: f64,
    string: []u8, // its own copy
    array: std.ArrayList(*Node),
    object: std.ArrayList(Pair), // insertion order, no hash table

    fn new(v: Node) !*Node {
        const n = try gpa.create(Node);
        n.* = v;
        return n;
    }

    /// A string of its own, written by std.fmt.
    fn text(comptime format: []const u8, v: u64) !*Node {
        return new(.{ .string = try std.fmt.allocPrint(gpa, format, .{v}) });
    }

    fn put(o: *Node, key: []const u8, v: *Node) !void {
        try o.object.append(gpa, .{ .key = key, .value = v });
    }

    fn push(a: *Node, v: *Node) !void {
        try a.array.append(gpa, v);
    }

    fn free(n: *Node) void {
        switch (n.*) {
            .string => |s| gpa.free(s),
            .array => |*items| {
                for (items.items) |v| v.free();
                items.deinit(gpa);
            },
            .object => |*members| {
                for (members.items) |m| m.value.free();
                members.deinit(gpa);
            },
            else => {},
        }
        gpa.destroy(n);
    }
};

/// state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
const Gen = struct {
    state: u64,

    fn next(g: *Gen) u64 {
        g.state = g.state *% 6364136223846793005 +% 1442695040888963407;
        return g.state >> 33;
    }

    /// Record i, members in alphabetical order, each draw in writing order (the count of tags
    /// before the tags).
    fn record(g: *Gen, i: u64) !*Node {
        const r = try Node.new(.{ .object = .empty });
        try r.put("active", try Node.new(.{ .boolean = g.next() % 2 == 0 }));
        try r.put("big", try Node.new(.{ .integer = @as(i64, @intCast(g.next() % 1000000007)) * 1000 }));
        try r.put("id", try Node.new(.{ .integer = @intCast(i) }));
        try r.put("name", try Node.text("user-{d}", g.next() % 1000000));
        const depth = try Node.new(.{ .object = .empty });
        try depth.put("value", try Node.new(.{ .integer = @intCast(i % 1000) }));
        const nested = try Node.new(.{ .object = .empty });
        try nested.put("depth", depth);
        try r.put("nested", nested);
        if (i % 16 == 0) {
            try r.put("note", try Node.new(.{ .string = try gpa.dupe(u8, "line\n\"quoted\"\\end") }));
        } else {
            try r.put("note", try Node.text("note {d}", i));
        }
        const scores = try Node.new(.{ .array = .empty });
        for (0..4) |_| try scores.push(try Node.new(.{ .float = @as(f64, @floatFromInt(2 * (g.next() % 200000) + 1)) / 4.0 }));
        try r.put("scores", scores);
        const count = g.next() % 4;
        const tags = try Node.new(.{ .array = .empty });
        for (0..count) |_| try tags.push(try Node.text("t{d}", g.next() % 50));
        try r.put("tags", tags);
        return r;
    }
};

fn build(n: u64) !*Node {
    var g: Gen = .{ .state = 42 };
    const records = try Node.new(.{ .array = .empty });
    for (0..n) |i| try records.push(try g.record(i));
    const root = try Node.new(.{ .object = .empty });
    try root.put("count", try Node.new(.{ .integer = @intCast(n) }));
    try root.put("records", records);
    return root;
}

/// \" \\ \n \r \t, \u00xx for the other bytes under 0x20, the rest as is.
fn string(out: *std.ArrayList(u8), s: []const u8) !void {
    const hex = "0123456789abcdef";
    try out.append(gpa, '"');
    for (s) |c| {
        switch (c) {
            '"' => try out.appendSlice(gpa, "\\\""),
            '\\' => try out.appendSlice(gpa, "\\\\"),
            '\n' => try out.appendSlice(gpa, "\\n"),
            '\r' => try out.appendSlice(gpa, "\\r"),
            '\t' => try out.appendSlice(gpa, "\\t"),
            0...0x08, 0x0b, 0x0c, 0x0e...0x1f => try out.appendSlice(gpa, &.{ '\\', 'u', '0', '0', hex[c >> 4], hex[c & 15] }),
            else => try out.append(gpa, c),
        }
    }
    try out.append(gpa, '"');
}

fn write(out: *std.ArrayList(u8), n: *const Node) !void {
    switch (n.*) {
        .boolean => |b| try out.appendSlice(gpa, if (b) "true" else "false"),
        .integer => |i| try out.print(gpa, "{d}", .{i}),
        // {d}: the shortest text that reads back the same double, never an exponent here.
        .float => |f| try out.print(gpa, "{d}", .{f}),
        .string => |s| try string(out, s),
        .array => |items| {
            try out.append(gpa, '[');
            for (items.items, 0..) |v, k| {
                if (k > 0) try out.append(gpa, ',');
                try write(out, v);
            }
            try out.append(gpa, ']');
        },
        .object => |members| {
            try out.append(gpa, '{');
            for (members.items, 0..) |m, k| {
                if (k > 0) try out.append(gpa, ',');
                try string(out, m.key);
                try out.append(gpa, ':');
                try write(out, m.value);
            }
            try out.append(gpa, '}');
        },
    }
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
    var last: std.ArrayList(u8) = .empty;
    defer last.deinit(gpa);
    for (0..10) |_| {
        const tree = try build(n);
        var text: std.ArrayList(u8) = .empty;
        try write(&text, tree);
        bytes += text.items.len;
        last.deinit(gpa);
        last = text;
        tree.free();
    }
    var buf: [64]u8 = undefined;
    const line = try std.fmt.bufPrint(&buf, "bytes={d} crc32={d}\n", .{ bytes, crc32(last.items) });
    _ = std.c.write(1, line.ptr, line.len);
}
