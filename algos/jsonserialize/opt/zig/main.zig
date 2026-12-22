// jsonserialize, table opt (SPEC.md §5.4 and annex A.6), Zig, no library. The single's algorithm,
// one round after the other: 10 times, builds the document of n records (generator from state 42)
// as a tree of nodes created one by one with std.heap.c_allocator (objects: ArrayList of (key,
// node) pairs in insertion order, arrays: ArrayList of nodes, every list born empty), writes it
// with the hand-written recursive serializer into an ArrayList(u8) born empty (strings escaped by
// hand, numbers through std.fmt's {d}), then frees the tree. Prints the bytes of the 10 texts and
// the CRC-32 (IEEE, hand-written on a 256-entry table) of the last one.
// One feature of §5.4, family 1, inside each round, with BENCH_CPU std.Threads and contiguous
// blocks of records: the generator runs on the main thread, in order, and keeps its draws (as
// fasta's multi does); each thread builds one block of records from them, appended in order to the
// records array. The serializer splits an array of at least par_min elements into blocks, each
// written by its own thread into its own buffer, appended in order to the text. The records are
// freed by the threads in the blocks they were built in.
const std = @import("std");

/// The default allocation of the language (malloc), as annex A.5 names it for Zig.
const gpa = std.heap.c_allocator;

/// The smallest array whose elements are written and freed by several threads.
const par_min = 256;

const Error = std.mem.Allocator.Error;

const Pair = struct { key: []const u8, value: *Node };

/// A node, created one by one.
const Node = union(enum) {
    boolean: bool,
    integer: i64,
    float: f64,
    string: []u8, // its own copy
    array: std.ArrayList(*Node),
    object: std.ArrayList(Pair), // insertion order, no hash table

    fn new(v: Node) Error!*Node {
        const n = try gpa.create(Node);
        n.* = v;
        return n;
    }

    /// A string of its own, written by std.fmt.
    fn text(comptime format: []const u8, v: u64) Error!*Node {
        return new(.{ .string = try std.fmt.allocPrint(gpa, format, .{v}) });
    }

    fn put(o: *Node, key: []const u8, v: *Node) Error!void {
        try o.object.append(gpa, .{ .key = key, .value = v });
    }

    fn push(a: *Node, v: *Node) Error!void {
        try a.array.append(gpa, v);
    }

    /// Frees the tree; with t > 1, the elements of a large array are freed by t threads, in the
    /// contiguous blocks of build, so that each thread frees what one thread allocated.
    fn free(n: *Node, t: usize) void {
        switch (n.*) {
            .string => |s| gpa.free(s),
            .array => |*items| {
                if (t > 1 and items.items.len >= par_min) {
                    parallel(t, freeBlock, .{ items.items, t });
                } else {
                    for (items.items) |v| v.free(t);
                }
                items.deinit(gpa);
            },
            .object => |*members| {
                for (members.items) |m| m.value.free(t);
                members.deinit(gpa);
            },
            else => {},
        }
        gpa.destroy(n);
    }
};

fn freeBlock(j: usize, items: []const *Node, t: usize) void {
    for (items[lo(j, t, items.len)..lo(j + 1, t, items.len)]) |v| v.free(1);
}

/// Block j of the t contiguous blocks of 0..len: lo(j)..lo(j + 1).
fn lo(j: usize, t: usize, len: usize) usize {
    return j * len / t;
}

/// Runs f(j, args...) on t threads, j = 0..t-1, and waits for them.
fn parallel(t: usize, comptime f: anytype, args: anytype) void {
    const threads = gpa.alloc(std.Thread, t) catch @panic("out of memory");
    defer gpa.free(threads);
    for (threads, 0..) |*th, j| th.* = std.Thread.spawn(.{}, f, .{j} ++ args) catch @panic("cannot spawn a thread");
    for (threads) |th| th.join();
}

/// state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
const Gen = struct {
    state: u64,

    fn next(g: *Gen) u64 {
        g.state = g.state *% 6364136223846793005 +% 1442695040888963407;
        return g.state >> 33;
    }

    /// The draws of one record, in writing order: active, big, name and the 4 scores, the count
    /// of tags, then the tags. r < 2^31 fits in a u32.
    fn draws(g: *Gen, out: *std.ArrayList(u32)) Error!void {
        for (0..7) |_| try out.append(gpa, @intCast(g.next()));
        const count = g.next();
        try out.append(gpa, @intCast(count));
        for (0..count % 4) |_| try out.append(gpa, @intCast(g.next()));
    }
};

/// The draws of a block of records, taken in order.
const Draws = struct {
    d: []const u32,
    k: usize = 0,

    fn next(s: *Draws) u64 {
        defer s.k += 1;
        return s.d[s.k];
    }

    /// Record i, members in alphabetical order, as in the single.
    fn record(s: *Draws, i: u64) Error!*Node {
        const r = try Node.new(.{ .object = .empty });
        try r.put("active", try Node.new(.{ .boolean = s.next() % 2 == 0 }));
        try r.put("big", try Node.new(.{ .integer = @as(i64, @intCast(s.next() % 1000000007)) * 1000 }));
        try r.put("id", try Node.new(.{ .integer = @intCast(i) }));
        try r.put("name", try Node.text("user-{d}", s.next() % 1000000));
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
        for (0..4) |_| try scores.push(try Node.new(.{ .float = @as(f64, @floatFromInt(2 * (s.next() % 200000) + 1)) / 4.0 }));
        try r.put("scores", scores);
        const count = s.next() % 4;
        const tags = try Node.new(.{ .array = .empty });
        for (0..count) |_| try tags.push(try Node.text("t{d}", s.next() % 50));
        try r.put("tags", tags);
        return r;
    }
};

fn buildBlock(j: usize, d: []const u32, starts: []const usize, n: u64, parts: []std.ArrayList(*Node)) void {
    const t = parts.len;
    var s: Draws = .{ .d = d[starts[j]..starts[j + 1]] };
    for (lo(j, t, n)..lo(j + 1, t, n)) |i| {
        parts[j].append(gpa, s.record(i) catch @panic("out of memory")) catch @panic("out of memory");
    }
}

fn build(n: u64, t: usize) Error!*Node {
    var g: Gen = .{ .state = 42 };
    var d: std.ArrayList(u32) = .empty;
    defer d.deinit(gpa);
    const starts = try gpa.alloc(usize, t + 1); // the first draw of each block, then the end
    defer gpa.free(starts);
    for (0..t) |j| {
        starts[j] = d.items.len;
        for (lo(j, t, n)..lo(j + 1, t, n)) |_| try g.draws(&d);
    }
    starts[t] = d.items.len;
    const parts = try gpa.alloc(std.ArrayList(*Node), t);
    defer gpa.free(parts);
    @memset(parts, .empty);
    parallel(t, buildBlock, .{ d.items, starts, n, parts });
    const records = try Node.new(.{ .array = .empty });
    for (parts) |*part| {
        try records.array.appendSlice(gpa, part.items);
        part.deinit(gpa);
    }
    const root = try Node.new(.{ .object = .empty });
    try root.put("count", try Node.new(.{ .integer = @intCast(n) }));
    try root.put("records", records);
    return root;
}

/// \" \\ \n \r \t, \u00xx for the other bytes under 0x20, the rest as is.
fn string(out: *std.ArrayList(u8), s: []const u8) Error!void {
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

fn writeBlock(j: usize, items: []const *Node, parts: []std.ArrayList(u8)) void {
    const t = parts.len;
    for (lo(j, t, items.len)..lo(j + 1, t, items.len)) |k| {
        if (k > 0) parts[j].append(gpa, ',') catch @panic("out of memory");
        write(&parts[j], items[k], 1) catch @panic("out of memory");
    }
}

/// The serializer of the single; with t > 1, the elements of a large array are split into t
/// contiguous blocks, each written by its own thread into its own buffer, appended in order.
fn write(out: *std.ArrayList(u8), n: *const Node, t: usize) Error!void {
    switch (n.*) {
        .boolean => |b| try out.appendSlice(gpa, if (b) "true" else "false"),
        .integer => |i| try out.print(gpa, "{d}", .{i}),
        // {d}: the shortest text that reads back the same double, never an exponent here.
        .float => |f| try out.print(gpa, "{d}", .{f}),
        .string => |s| try string(out, s),
        .array => |items| {
            try out.append(gpa, '[');
            if (t > 1 and items.items.len >= par_min) {
                const parts = try gpa.alloc(std.ArrayList(u8), t);
                defer gpa.free(parts);
                @memset(parts, .empty);
                parallel(t, writeBlock, .{ items.items, parts });
                for (parts) |*part| {
                    try out.appendSlice(gpa, part.items);
                    part.deinit(gpa);
                }
            } else {
                for (items.items, 0..) |v, k| {
                    if (k > 0) try out.append(gpa, ',');
                    try write(out, v, t);
                }
            }
            try out.append(gpa, ']');
        },
        .object => |members| {
            try out.append(gpa, '{');
            for (members.items, 0..) |m, k| {
                if (k > 0) try out.append(gpa, ',');
                try string(out, m.key);
                try out.append(gpa, ':');
                try write(out, m.value, t);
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

/// BENCH_CPU when it holds a positive number, else the processors available.
fn threadCount() usize {
    if (std.c.getenv("BENCH_CPU")) |v| {
        const t = std.fmt.parseInt(usize, std.mem.span(v), 10) catch 0;
        if (t > 0) return t;
    }
    return std.Thread.getCpuCount() catch 1;
}

pub fn main(init: std.process.Init.Minimal) !void {
    var args = init.args.iterate();
    _ = args.skip();
    const n: u64 = if (args.next()) |a| try std.fmt.parseInt(u64, a, 10) else 1000;
    const t = threadCount();
    var bytes: usize = 0;
    var last: std.ArrayList(u8) = .empty;
    defer last.deinit(gpa);
    for (0..10) |_| {
        const tree = try build(n, t);
        var text: std.ArrayList(u8) = .empty;
        try write(&text, tree, t);
        bytes += text.items.len;
        last.deinit(gpa);
        last = text;
        tree.free(t);
    }
    var buf: [64]u8 = undefined;
    const line = try std.fmt.bufPrint(&buf, "bytes={d} crc32={d}\n", .{ bytes, crc32(last.items) });
    _ = std.c.write(1, line.ptr, line.len);
}
