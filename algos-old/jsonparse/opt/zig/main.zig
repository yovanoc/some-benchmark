// jsonparse, optimized table (see SPEC.md, section 5.4): the single-thread algorithm (single/README.md), with
// the 10 parse-and-walk rounds taken one by one from an atomic counter by BENCH_CPU std.Threads (at
// most 10); each round parses its own tree (std.heap.c_allocator per node, no arena), walks it and
// frees it; the totals of round 9 are printed.
const std = @import("std");

const a = std.heap.c_allocator;

// ---- Writing the document ----

const Gen = struct {
    state: u64,

    fn next(g: *Gen) u64 {
        g.state = g.state *% 6364136223846793005 +% 1442695040888963407;
        return g.state >> 33;
    }
};

const Text = std.ArrayList(u8);

fn put(b: *Text, s: []const u8) !void {
    try b.appendSlice(a, s);
}

/// A JSON string: quotes, \" \\ and control characters escaped.
fn putStr(b: *Text, s: []const u8) !void {
    try b.append(a, '"');
    for (s) |c| switch (c) {
        '"' => try put(b, "\\\""),
        '\\' => try put(b, "\\\\"),
        '\n' => try put(b, "\\n"),
        '\r' => try put(b, "\\r"),
        '\t' => try put(b, "\\t"),
        0...8, 11, 12, 14...0x1f => try b.print(a, "\\u{x:0>4}", .{c}),
        else => try b.append(a, c),
    };
    try b.append(a, '"');
}

fn record(b: *Text, g: *Gen, i: u64) !void {
    var t: [48]u8 = undefined;
    try b.print(a, "{{\"active\":{}", .{g.next() % 2 == 0});
    try b.print(a, ",\"big\":{d}", .{@as(i64, @intCast(g.next() % 1000000007)) * 1000});
    try b.print(a, ",\"id\":{d}", .{i});
    try put(b, ",\"name\":");
    try putStr(b, try std.fmt.bufPrint(&t, "user-{d}", .{g.next() % 1000000}));
    try b.print(a, ",\"nested\":{{\"depth\":{{\"value\":{d}}}}}", .{i % 1000});
    try put(b, ",\"note\":");
    if (i % 16 == 0) {
        try putStr(b, "line\n\"quoted\"\\end");
    } else {
        try putStr(b, try std.fmt.bufPrint(&t, "note {d}", .{i}));
    }
    try put(b, ",\"scores\":[");
    for (0..4) |k| {
        if (k > 0) try b.append(a, ',');
        // {d} of an f64: the shortest form, here an exact quarter without trailing zeros.
        try b.print(a, "{d}", .{@as(f64, @floatFromInt(2 * (g.next() % 200000) + 1)) / 4.0});
    }
    try put(b, "],\"tags\":[");
    const count = g.next() % 4;
    for (0..count) |k| {
        if (k > 0) try b.append(a, ',');
        try putStr(b, try std.fmt.bufPrint(&t, "t{d}", .{g.next() % 50}));
    }
    try put(b, "]}");
}

fn build(n: u64) !Text {
    var g: Gen = .{ .state = 42 };
    var b: Text = .empty;
    try b.print(a, "{{\"count\":{d},\"records\":[", .{n});
    for (0..n) |i| {
        if (i > 0) try b.append(a, ',');
        try record(&b, &g, i);
    }
    try put(&b, "]}");
    return b;
}

// ---- The tree and its parser ----

const Member = struct { key: []u8, value: *Node };

const Node = union(enum) {
    object: std.ArrayList(Member), // members in text order
    array: std.ArrayList(*Node),
    string: []u8, // decoded UTF-8
    integer: i64,
    real: f64,
    @"true",
    @"false",
    @"null",
};

const Error = error{ InvalidJson, OutOfMemory };

const Parser = struct {
    s: []const u8,
    i: usize = 0,

    fn peek(p: *Parser) u8 {
        return if (p.i < p.s.len) p.s[p.i] else 0;
    }

    fn ws(p: *Parser) void {
        while (true) switch (p.peek()) {
            ' ', '\t', '\n', '\r' => p.i += 1,
            else => return,
        };
    }

    fn expect(p: *Parser, c: u8) Error!void {
        if (p.peek() != c) return error.InvalidJson;
        p.i += 1;
    }

    fn hex4(p: *Parser) Error!u21 {
        if (p.i + 4 > p.s.len) return error.InvalidJson;
        const v = std.fmt.parseInt(u16, p.s[p.i .. p.i + 4], 16) catch return error.InvalidJson;
        p.i += 4;
        return v;
    }

    /// Decodes the string after its opening quote into a new buffer; ends after the closing quote.
    fn string(p: *Parser) Error![]u8 {
        var end = p.i;
        while (true) {
            if (end >= p.s.len) return error.InvalidJson;
            if (p.s[end] == '"') break;
            end += if (p.s[end] == '\\') 2 else 1;
        }
        const out = try a.alloc(u8, end - p.i); // decoded never longer than raw
        var o: usize = 0;
        while (p.s[p.i] != '"') {
            const c = p.s[p.i];
            p.i += 1;
            if (c != '\\') {
                out[o] = c;
                o += 1;
                continue;
            }
            const e = p.s[p.i];
            p.i += 1;
            switch (e) {
                '"', '\\', '/' => out[o] = e,
                'b' => out[o] = 8,
                'f' => out[o] = 12,
                'n' => out[o] = '\n',
                'r' => out[o] = '\r',
                't' => out[o] = '\t',
                'u' => {
                    var cp: u21 = try p.hex4();
                    if (cp >= 0xD800 and cp < 0xDC00 and std.mem.startsWith(u8, p.s[p.i..], "\\u")) {
                        const save = p.i;
                        p.i += 2;
                        const lo = try p.hex4();
                        if (lo >= 0xDC00 and lo < 0xE000) cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00) else p.i = save;
                    }
                    if (cp >= 0xD800 and cp < 0xE000) cp = 0xFFFD; // lone surrogate
                    o += std.unicode.utf8Encode(cp, out[o..]) catch unreachable;
                    continue;
                },
                else => return error.InvalidJson,
            }
            o += 1;
        }
        p.i += 1;
        return if (o == out.len) out else try a.realloc(out, o);
    }

    fn node(v: Node) Error!*Node {
        const n = try a.create(Node);
        n.* = v;
        return n;
    }

    fn literal(p: *Parser, word: []const u8, v: Node) Error!*Node {
        if (!std.mem.startsWith(u8, p.s[p.i..], word)) return error.InvalidJson;
        p.i += word.len;
        return node(v);
    }

    fn value(p: *Parser) Error!*Node {
        p.ws();
        switch (p.peek()) {
            '{' => {
                p.i += 1;
                var members: std.ArrayList(Member) = .empty;
                p.ws();
                if (p.peek() == '}') {
                    p.i += 1;
                    return node(.{ .object = members });
                }
                while (true) {
                    p.ws();
                    try p.expect('"');
                    const key = try p.string();
                    p.ws();
                    try p.expect(':');
                    try members.append(a, .{ .key = key, .value = try p.value() });
                    p.ws();
                    if (p.peek() == ',') {
                        p.i += 1;
                        continue;
                    }
                    try p.expect('}');
                    return node(.{ .object = members });
                }
            },
            '[' => {
                p.i += 1;
                var items: std.ArrayList(*Node) = .empty;
                p.ws();
                if (p.peek() == ']') {
                    p.i += 1;
                    return node(.{ .array = items });
                }
                while (true) {
                    try items.append(a, try p.value());
                    p.ws();
                    if (p.peek() == ',') {
                        p.i += 1;
                        continue;
                    }
                    try p.expect(']');
                    return node(.{ .array = items });
                }
            },
            '"' => {
                p.i += 1;
                return node(.{ .string = try p.string() });
            },
            't' => return p.literal("true", .@"true"),
            'f' => return p.literal("false", .@"false"),
            'n' => return p.literal("null", .@"null"),
            else => {
                const start = p.i;
                const neg = p.peek() == '-';
                if (neg) p.i += 1;
                if (!std.ascii.isDigit(p.peek())) return error.InvalidJson;
                var v: u64 = 0;
                // shortcut: no overflow check, the document stays far below 2^63
                while (std.ascii.isDigit(p.peek())) : (p.i += 1) v = v *% 10 +% (p.peek() - '0');
                switch (p.peek()) {
                    '.', 'e', 'E' => {
                        while (true) switch (p.peek()) {
                            '0'...'9', '.', 'e', 'E', '+', '-' => p.i += 1,
                            else => break,
                        };
                        const r = std.fmt.parseFloat(f64, p.s[start..p.i]) catch return error.InvalidJson;
                        return node(.{ .real = r });
                    },
                    else => {
                        const iv: i64 = @bitCast(v);
                        return node(.{ .integer = if (neg) 0 -% iv else iv });
                    },
                }
            },
        }
    }
};

fn parse(text: []const u8) Error!*Node {
    var p: Parser = .{ .s = text };
    const root = try p.value();
    p.ws();
    if (p.i != text.len) return error.InvalidJson;
    return root;
}

fn release(n: *Node) void {
    switch (n.*) {
        .object => |*o| {
            for (o.items) |m| {
                a.free(m.key);
                release(m.value);
            }
            o.deinit(a);
        },
        .array => |*l| {
            for (l.items) |e| release(e);
            l.deinit(a);
        },
        .string => |s| a.free(s),
        else => {},
    }
    a.destroy(n);
}

// ---- The walk ----

const Walk = struct {
    objects: u64 = 0,
    arrays: u64 = 0,
    strings: u64 = 0,
    string_bytes: u64 = 0,
    trues: u64 = 0,
    integers: i64 = 0,
    quarters: i64 = 0,

    fn visit(w: *Walk, n: *const Node) void {
        switch (n.*) {
            .object => |o| {
                w.objects += 1;
                for (o.items) |m| {
                    w.string_bytes += m.key.len;
                    w.visit(m.value);
                }
            },
            .array => |l| {
                w.arrays += 1;
                for (l.items) |e| w.visit(e);
            },
            .string => |s| {
                w.strings += 1;
                w.string_bytes += s.len;
            },
            .integer => |i| w.integers +%= i,
            .real => |r| w.quarters += @intFromFloat(r * 4.0),
            .@"true" => w.trues += 1,
            .@"false", .@"null" => {},
        }
    }
};

/// BENCH_CPU (benchmark harness) when it holds a positive number, else the processors available.
fn benchCpu() !usize {
    if (std.c.getenv("BENCH_CPU")) |p| {
        const n = std.fmt.parseInt(usize, std.mem.span(p), 10) catch 0;
        if (n > 0) return n;
    }
    return std.Thread.getCpuCount();
}

const rounds = 10;

const Shared = struct {
    text: []const u8,
    next: std.atomic.Value(usize) = .init(0),
    walks: [rounds]Walk = @splat(.{}),
};

fn worker(sh: *Shared) void {
    while (true) {
        const round = sh.next.fetchAdd(1, .monotonic);
        if (round >= rounds) return;
        const tree = parse(sh.text) catch @panic("invalid JSON");
        var w: Walk = .{};
        w.visit(tree);
        release(tree);
        sh.walks[round] = w;
    }
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: u64 = if (args.len > 1) try std.fmt.parseInt(u64, args[1], 10) else 1000;
    var text = try build(n);
    defer text.deinit(a);

    var sh: Shared = .{ .text = text.items };
    var running: [rounds]std.Thread = undefined;
    const nt = @min(try benchCpu(), rounds);
    for (running[0..nt]) |*t| t.* = try std.Thread.spawn(.{}, worker, .{&sh});
    for (running[0..nt]) |t| t.join();
    const last = sh.walks[rounds - 1];

    var buf: [256]u8 = undefined;
    const out = try std.fmt.bufPrint(&buf, "bytes={d} objects={d} arrays={d} strings={d} stringBytes={d} trues={d} integers={d} quarters={d}\n", .{
        text.items.len, last.objects, last.arrays, last.strings, last.string_bytes, last.trues, last.integers, last.quarters,
    });
    _ = std.c.write(1, out.ptr, out.len);
}
