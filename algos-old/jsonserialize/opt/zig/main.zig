// jsonserialize, optimized table (see SPEC.md, section 5.4): the single-thread algorithm (see single/README.md),
// with the 10 rounds taken one by one from an atomic counter by BENCH_CPU std.Threads (at most 10),
// each round with its own generator; the text of the last round is kept. No arena: each node is
// created and destroyed with the default allocator, as in the single table.
// Zig version: a tree of nodes created one by one with the default allocator (objects: ArrayList of
// (key, node) pairs; arrays: ArrayList of nodes), written by a hand-written recursive serializer
// into a growing ArrayList(u8), then a hand-written CRC-32 on a 256-entry table.
// 10 times, builds the document of n records and writes it in compact form; prints the size
// and the CRC-32 (IEEE) of the last text.
const std = @import("std");
const Allocator = std.mem.Allocator;

const rounds = 10;

const Pair = struct { key: []const u8, value: *Node };

const Node = union(enum) {
    boolean: bool,
    integer: i64,
    float: f64,
    string: struct { s: []const u8, owned: bool },
    array: std.ArrayList(*Node),
    object: std.ArrayList(Pair),

    fn new(a: Allocator, v: Node) !*Node {
        const n = try a.create(Node);
        n.* = v;
        return n;
    }

    fn put(o: *Node, a: Allocator, key: []const u8, v: *Node) !void {
        try o.object.append(a, .{ .key = key, .value = v });
    }

    fn push(o: *Node, a: Allocator, v: *Node) !void {
        try o.array.append(a, v);
    }

    fn free(n: *Node, a: Allocator) void {
        switch (n.*) {
            .string => |s| if (s.owned) a.free(s.s),
            .array => |*items| {
                for (items.items) |v| v.free(a);
                items.deinit(a);
            },
            .object => |*members| {
                for (members.items) |m| m.value.free(a);
                members.deinit(a);
            },
            else => {},
        }
        a.destroy(n);
    }
};

const Gen = struct {
    state: u64,

    fn next(g: *Gen) u64 {
        g.state = g.state *% 6364136223846793005 +% 1442695040888963407;
        return g.state >> 33;
    }

    fn text(a: Allocator, comptime prefix: []const u8, v: u64) !*Node {
        return Node.new(a, .{ .string = .{ .s = try std.fmt.allocPrint(a, prefix ++ "{d}", .{v}), .owned = true } });
    }

    fn record(g: *Gen, a: Allocator, i: u64) !*Node {
        const r = try Node.new(a, .{ .object = .empty });
        try r.put(a, "active", try Node.new(a, .{ .boolean = g.next() % 2 == 0 }));
        try r.put(a, "big", try Node.new(a, .{ .integer = @as(i64, @intCast(g.next() % 1000000007)) * 1000 }));
        try r.put(a, "id", try Node.new(a, .{ .integer = @intCast(i) }));
        try r.put(a, "name", try text(a, "user-", g.next() % 1000000));
        const depth = try Node.new(a, .{ .object = .empty });
        try depth.put(a, "value", try Node.new(a, .{ .integer = @intCast(i % 1000) }));
        const nested = try Node.new(a, .{ .object = .empty });
        try nested.put(a, "depth", depth);
        try r.put(a, "nested", nested);
        const note = if (i % 16 == 0)
            try Node.new(a, .{ .string = .{ .s = "line\n\"quoted\"\\end", .owned = false } })
        else
            try text(a, "note ", i);
        try r.put(a, "note", note);
        const scores = try Node.new(a, .{ .array = .empty });
        for (0..4) |_| {
            try scores.push(a, try Node.new(a, .{ .float = @as(f64, @floatFromInt(2 * (g.next() % 200000) + 1)) / 4.0 }));
        }
        try r.put(a, "scores", scores);
        const count = g.next() % 4;
        const tags = try Node.new(a, .{ .array = .empty });
        for (0..count) |_| try tags.push(a, try text(a, "t", g.next() % 50));
        try r.put(a, "tags", tags);
        return r;
    }
};

fn build(a: Allocator, n: u64) !*Node {
    var g: Gen = .{ .state = 42 };
    const root = try Node.new(a, .{ .object = .empty });
    try root.put(a, "count", try Node.new(a, .{ .integer = @intCast(n) }));
    const records = try Node.new(a, .{ .array = .empty });
    for (0..n) |i| try records.push(a, try g.record(a, i));
    try root.put(a, "records", records);
    return root;
}

fn string(out: *std.ArrayList(u8), a: Allocator, s: []const u8) !void {
    const hex = "0123456789abcdef";
    try out.append(a, '"');
    for (s) |c| {
        switch (c) {
            '"' => try out.appendSlice(a, "\\\""),
            '\\' => try out.appendSlice(a, "\\\\"),
            '\n' => try out.appendSlice(a, "\\n"),
            '\r' => try out.appendSlice(a, "\\r"),
            '\t' => try out.appendSlice(a, "\\t"),
            0...0x08, 0x0b, 0x0c, 0x0e...0x1f => try out.appendSlice(a, &.{ '\\', 'u', '0', '0', hex[c >> 4], hex[c & 15] }),
            else => try out.append(a, c),
        }
    }
    try out.append(a, '"');
}

fn serialize(out: *std.ArrayList(u8), a: Allocator, n: *const Node) !void {
    var num: [32]u8 = undefined;
    switch (n.*) {
        .boolean => |b| try out.appendSlice(a, if (b) "true" else "false"),
        .integer => |i| try out.appendSlice(a, try std.fmt.bufPrint(&num, "{d}", .{i})),
        // {d}: the shortest text that reads back the same double, never an exponent.
        .float => |f| try out.appendSlice(a, try std.fmt.bufPrint(&num, "{d}", .{f})),
        .string => |s| try string(out, a, s.s),
        .array => |items| {
            try out.append(a, '[');
            for (items.items, 0..) |v, k| {
                if (k > 0) try out.append(a, ',');
                try serialize(out, a, v);
            }
            try out.append(a, ']');
        },
        .object => |members| {
            try out.append(a, '{');
            for (members.items, 0..) |m, k| {
                if (k > 0) try out.append(a, ',');
                try string(out, a, m.key);
                try out.append(a, ':');
                try serialize(out, a, m.value);
            }
            try out.append(a, '}');
        },
    }
}

/// Takes rounds from the shared counter until none is left; keeps the text of the last one.
fn worker(a: Allocator, n: u64, next: *std.atomic.Value(usize), last: *std.ArrayList(u8)) !void {
    while (true) {
        const round = next.fetchAdd(1, .monotonic);
        if (round >= rounds) return;
        var text: std.ArrayList(u8) = .empty;
        const document = try build(a, n);
        defer document.free(a);
        try serialize(&text, a, document);
        if (round == rounds - 1) last.* = text else text.deinit(a);
    }
}

fn run(a: Allocator, n: u64, next: *std.atomic.Value(usize), last: *std.ArrayList(u8)) void {
    worker(a, n, next, last) catch |e| std.debug.panic("{t}", .{e});
}

/// BENCH_CPU (benchmark harness) when it holds a positive number, else the processors available.
fn benchCpu() !usize {
    if (std.c.getenv("BENCH_CPU")) |p| {
        const n = std.fmt.parseInt(usize, std.mem.span(p), 10) catch 0;
        if (n > 0) return n;
    }
    return std.Thread.getCpuCount();
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: u64 = if (args.len > 1) try std.fmt.parseInt(u64, args[1], 10) else 1000;
    const gpa = init.gpa;

    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(gpa);
    var next = std.atomic.Value(usize).init(0);
    var running: [rounds]std.Thread = undefined;
    const nt = @min(try benchCpu(), rounds);
    for (running[0..nt]) |*t| t.* = try std.Thread.spawn(.{}, run, .{ gpa, n, &next, &text });
    for (running[0..nt]) |t| t.join();

    var table: [256]u32 = undefined;
    for (&table, 0..) |*t, k| {
        var c: u32 = @intCast(k);
        for (0..8) |_| c = if (c & 1 != 0) 0xEDB88320 ^ (c >> 1) else c >> 1;
        t.* = c;
    }
    var crc: u32 = 0xFFFFFFFF;
    for (text.items) |b| crc = table[(crc ^ b) & 0xFF] ^ (crc >> 8);

    var buf: [64]u8 = undefined;
    const out = try std.fmt.bufPrint(&buf, "bytes={d} crc32={d}\n", .{ text.items.len, crc ^ 0xFFFFFFFF });
    _ = std.c.write(1, out.ptr, out.len);
}
