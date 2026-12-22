// jsonparse, table opt (SPEC.md §5.4 and annex A.5), Zig, no library. The single's algorithm: the
// program writes the document of n records itself as compact JSON (members in alphabetical order,
// every string through an escaping function, numbers in the standard library's shortest form),
// then 10 times, one round after the other: parses the text with a hand-written recursive-descent
// parser (one function per kind of value) into a tree of nodes allocated one by one (objects:
// std.ArrayList of (key, node) pairs in text order, arrays: std.ArrayList of nodes, strings
// decoded into their own buffer), walks the tree recursively and frees it. Prints the length of
// the text and the counters summed over the 10 walks.
// Two features of §5.4. Family 1: the walk of an array of at least par_min elements (the records)
// is split into BENCH_CPU contiguous blocks, each walked by its own std.Thread, and their counters
// are added; the parser stays sequential. Family 7: the nodes, lists and strings of a tree are
// allocated one by one from a std.heap.FixedBufferAllocator, emptied at once after the walk
// instead of freed node by node; its buffer is reserved once and reused by every round (with
// family 1 alone, the opt took 0.97 × the single's time on the bench machine, JOURNAL.md). The
// document's text keeps std.heap.c_allocator.
const std = @import("std");

const a = std.heap.c_allocator;
/// The allocator of the tree being parsed: the FixedBufferAllocator of main (family 7).
var ta: std.mem.Allocator = undefined;
/// The bytes of the tree's buffer per byte of text; a tree that outgrows it stops the program.
const tree_factor = 16;
const Error = std.mem.Allocator.Error;

// ---- Writing the document ----

/// state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
const Gen = struct {
    state: u64,

    fn next(g: *Gen) u64 {
        g.state = g.state *% 6364136223846793005 +% 1442695040888963407;
        return g.state >> 33;
    }
};

const Text = std.ArrayList(u8);

/// A JSON string: \" \\ \n \r \t, \u00xx for the other control characters.
fn putStr(b: *Text, s: []const u8) Error!void {
    try b.append(a, '"');
    for (s) |c| switch (c) {
        '"' => try b.appendSlice(a, "\\\""),
        '\\' => try b.appendSlice(a, "\\\\"),
        '\n' => try b.appendSlice(a, "\\n"),
        '\r' => try b.appendSlice(a, "\\r"),
        '\t' => try b.appendSlice(a, "\\t"),
        0...8, 0x0b, 0x0c, 0x0e...0x1f => try b.print(a, "\\u{x:0>4}", .{c}),
        else => try b.append(a, c),
    };
    try b.append(a, '"');
}

/// The byte before a member ('{' or ','), its name and the colon.
fn key(b: *Text, before: u8, name: []const u8) Error!void {
    try b.append(a, before);
    try putStr(b, name);
    try b.append(a, ':');
}

/// Record i, each draw of the generator in writing order (the count of tags before the tags).
fn record(b: *Text, g: *Gen, i: u64) Error!void {
    var t: [32]u8 = undefined;
    try key(b, '{', "active");
    try b.appendSlice(a, if (g.next() % 2 == 0) "true" else "false");
    try key(b, ',', "big");
    try b.print(a, "{d}", .{@as(i64, @intCast(g.next() % 1000000007)) * 1000});
    try key(b, ',', "id");
    try b.print(a, "{d}", .{i});
    try key(b, ',', "name");
    try putStr(b, std.fmt.bufPrint(&t, "user-{d}", .{g.next() % 1000000}) catch unreachable);
    try key(b, ',', "nested");
    try key(b, '{', "depth");
    try key(b, '{', "value");
    try b.print(a, "{d}", .{i % 1000});
    try b.appendSlice(a, "}}");
    try key(b, ',', "note");
    if (i % 16 == 0) {
        try putStr(b, "line\n\"quoted\"\\end");
    } else {
        try putStr(b, std.fmt.bufPrint(&t, "note {d}", .{i}) catch unreachable);
    }
    try key(b, ',', "scores");
    try b.append(a, '[');
    for (0..4) |k| {
        if (k > 0) try b.append(a, ',');
        // {d} of an f64: the shortest text that reads back the same double, without exponent here.
        try b.print(a, "{d}", .{@as(f64, @floatFromInt(2 * (g.next() % 200000) + 1)) / 4.0});
    }
    try b.append(a, ']');
    try key(b, ',', "tags");
    try b.append(a, '[');
    const count = g.next() % 4;
    for (0..count) |k| {
        if (k > 0) try b.append(a, ',');
        try putStr(b, std.fmt.bufPrint(&t, "t{d}", .{g.next() % 50}) catch unreachable);
    }
    try b.appendSlice(a, "]}");
}

fn document(n: u64) Error!Text {
    var g: Gen = .{ .state = 42 };
    var b: Text = .empty;
    try key(&b, '{', "count");
    try b.print(a, "{d}", .{n});
    try key(&b, ',', "records");
    try b.append(a, '[');
    for (0..n) |i| {
        if (i > 0) try b.append(a, ',');
        try record(&b, &g, i);
    }
    try b.appendSlice(a, "]}");
    return b;
}

// ---- The tree and its parser ----

const Member = struct { key: std.ArrayList(u8), value: *Node };

/// A node, allocated one by one from the tree's FixedBufferAllocator: a tagged union.
const Node = union(enum) {
    object: std.ArrayList(Member), // members in text order, no hash table
    array: std.ArrayList(*Node),
    string: std.ArrayList(u8), // decoded UTF-8, in a buffer of the raw length
    integer: i64,
    real: f64,
    true,
    false,
    null,
};

fn node(v: Node) Error!*Node {
    const n = try ta.create(Node);
    n.* = v;
    return n;
}

const Parser = struct {
    s: []const u8,
    i: usize = 0,

    fn fail(p: *const Parser) noreturn {
        std.process.fatal("invalid JSON at byte {d}", .{p.i});
    }

    /// The current byte, 0 past the end.
    fn peek(p: *const Parser) u8 {
        return if (p.i < p.s.len) p.s[p.i] else 0;
    }

    fn ws(p: *Parser) void {
        while (true) switch (p.peek()) {
            ' ', '\t', '\n', '\r' => p.i += 1,
            else => return,
        };
    }

    fn expect(p: *Parser, c: u8) void {
        if (p.peek() != c) p.fail();
        p.i += 1;
    }

    fn value(p: *Parser) Error!*Node {
        p.ws();
        return switch (p.peek()) {
            '{' => p.object(),
            '[' => p.array(),
            '"' => node(.{ .string = try p.string() }),
            't' => p.literal("true", .true),
            'f' => p.literal("false", .false),
            'n' => p.literal("null", .null),
            '-', '0'...'9' => p.number(),
            else => p.fail(),
        };
    }

    fn object(p: *Parser) Error!*Node {
        p.expect('{');
        var members: std.ArrayList(Member) = .empty;
        p.ws();
        if (p.peek() == '}') {
            p.i += 1;
            return node(.{ .object = members });
        }
        while (true) {
            p.ws();
            const k = try p.string();
            p.ws();
            p.expect(':');
            try members.append(ta, .{ .key = k, .value = try p.value() });
            p.ws();
            switch (p.peek()) {
                ',' => p.i += 1,
                '}' => {
                    p.i += 1;
                    return node(.{ .object = members });
                },
                else => p.fail(),
            }
        }
    }

    fn array(p: *Parser) Error!*Node {
        p.expect('[');
        var items: std.ArrayList(*Node) = .empty;
        p.ws();
        if (p.peek() == ']') {
            p.i += 1;
            return node(.{ .array = items });
        }
        while (true) {
            try items.append(ta, try p.value());
            p.ws();
            switch (p.peek()) {
                ',' => p.i += 1,
                ']' => {
                    p.i += 1;
                    return node(.{ .array = items });
                },
                else => p.fail(),
            }
        }
    }

    /// The string at the current quote, decoded into a buffer of its raw length (the decoded
    /// text is never longer); ends after the closing quote.
    fn string(p: *Parser) Error!std.ArrayList(u8) {
        p.expect('"');
        var end = p.i;
        while (true) {
            if (end >= p.s.len) {
                p.i = end; // the end of the text
                p.fail();
            }
            switch (p.s[end]) {
                '"' => break,
                '\\' => end += 2,
                0...0x1f => {
                    p.i = end; // a control character
                    p.fail();
                },
                else => end += 1,
            }
        }
        var out = try std.ArrayList(u8).initCapacity(ta, end - p.i);
        while (p.i < end) {
            const c = p.s[p.i];
            p.i += 1;
            if (c != '\\') {
                out.appendAssumeCapacity(c);
                continue;
            }
            const e = p.s[p.i];
            p.i += 1;
            switch (e) {
                '"', '\\', '/' => out.appendAssumeCapacity(e),
                'b' => out.appendAssumeCapacity(8),
                'f' => out.appendAssumeCapacity(12),
                'n' => out.appendAssumeCapacity('\n'),
                'r' => out.appendAssumeCapacity('\r'),
                't' => out.appendAssumeCapacity('\t'),
                'u' => {
                    var c16: u21 = p.hex4();
                    if (c16 >= 0xD800 and c16 < 0xDC00 and std.mem.startsWith(u8, p.s[p.i..], "\\u")) {
                        const at = p.i;
                        p.i += 2;
                        const low = p.hex4();
                        if (low >= 0xDC00 and low < 0xE000) {
                            c16 = 0x10000 + ((c16 - 0xD800) << 10) + (low - 0xDC00);
                        } else {
                            p.i = at; // not a pair: that escape is read on its own
                        }
                    }
                    var buf: [4]u8 = undefined;
                    const len = std.unicode.utf8Encode(c16, &buf) catch p.fail(); // a lone surrogate
                    out.appendSliceAssumeCapacity(buf[0..len]);
                },
                else => {
                    p.i -= 1;
                    p.fail();
                },
            }
        }
        p.i += 1;
        return out;
    }

    fn hex4(p: *Parser) u21 {
        var v: u21 = 0;
        for (0..4) |_| {
            v = v << 4 | (std.fmt.charToDigit(p.peek(), 16) catch p.fail());
            p.i += 1;
        }
        return v;
    }

    /// -?(0|[1-9][0-9]*)(.[0-9]+)?([eE][+-]?[0-9]+)? : without '.', 'e' or 'E', an int64
    /// accumulated digit by digit; else a real, converted by the standard library.
    fn number(p: *Parser) Error!*Node {
        const start = p.i;
        const negative = p.peek() == '-';
        if (negative) p.i += 1;
        var v: i64 = 0; // built negative, so that minInt(i64) fits
        var overflow = false;
        switch (p.peek()) {
            '0' => p.i += 1,
            '1'...'9' => while (std.ascii.isDigit(p.peek())) : (p.i += 1) {
                const m, const o1 = @mulWithOverflow(v, 10);
                const d, const o2 = @subWithOverflow(m, @as(i64, p.peek() - '0'));
                if (o1 | o2 != 0) overflow = true else v = d; // an error only if the number is an integer
            },
            else => p.fail(),
        }
        var real = false;
        if (p.peek() == '.') {
            real = true;
            p.i += 1;
            p.digits();
        }
        if (p.peek() == 'e' or p.peek() == 'E') {
            real = true;
            p.i += 1;
            if (p.peek() == '+' or p.peek() == '-') p.i += 1;
            p.digits();
        }
        if (real) return node(.{ .real = std.fmt.parseFloat(f64, p.s[start..p.i]) catch p.fail() });
        if (overflow or (!negative and v == std.math.minInt(i64))) p.fail(); // beyond int64
        return node(.{ .integer = if (negative) v else -v });
    }

    /// One digit or more.
    fn digits(p: *Parser) void {
        if (!std.ascii.isDigit(p.peek())) p.fail();
        while (std.ascii.isDigit(p.peek())) p.i += 1;
    }

    fn literal(p: *Parser, word: []const u8, v: Node) Error!*Node {
        if (!std.mem.startsWith(u8, p.s[p.i..], word)) p.fail();
        p.i += word.len;
        return node(v);
    }
};

fn parse(text: []const u8) Error!*Node {
    var p: Parser = .{ .s = text };
    const root = try p.value();
    p.ws();
    if (p.i != text.len) p.fail();
    return root;
}

// ---- The walk ----

/// The smallest array whose elements are walked by several threads.
const par_min = 256;

/// A block of contiguous elements, walked by its own thread.
const Block = struct {
    items: []const *Node,
    c: Counters = .{},
    thread: std.Thread = undefined,

    fn walk(b: *Block) void {
        var c: Counters = .{}; // on this thread's stack: no false sharing with the other blocks
        for (b.items) |e| c.visit(e, 1);
        b.c = c;
    }
};

const Counters = struct {
    objects: u64 = 0,
    arrays: u64 = 0,
    strings: u64 = 0,
    string_bytes: u64 = 0,
    trues: u64 = 0,
    integers: i64 = 0,
    quarters: i64 = 0,

    /// The walk of the single; with t > 1, the elements of a large array are split into t
    /// contiguous blocks, each walked by its own thread (sums: the same in any order).
    fn visit(c: *Counters, n: *const Node, t: usize) void {
        switch (n.*) {
            .object => |o| {
                c.objects += 1;
                for (o.items) |m| {
                    c.string_bytes += m.key.items.len;
                    c.visit(m.value, t);
                }
            },
            .array => |l| {
                c.arrays += 1;
                if (t > 1 and l.items.len >= par_min) {
                    const size = (l.items.len + t - 1) / t;
                    const blocks = a.alloc(Block, (l.items.len + size - 1) / size) catch std.process.fatal("out of memory", .{});
                    defer a.free(blocks);
                    for (blocks, 0..) |*b, k| {
                        b.* = .{ .items = l.items[k * size .. @min((k + 1) * size, l.items.len)] };
                        b.thread = std.Thread.spawn(.{}, Block.walk, .{b}) catch |err| std.process.fatal("cannot spawn a thread: {t}", .{err});
                    }
                    for (blocks) |*b| {
                        b.thread.join();
                        c.add(b.c);
                    }
                } else {
                    for (l.items) |e| c.visit(e, t);
                }
            },
            .string => |s| {
                c.strings += 1;
                c.string_bytes += s.items.len;
            },
            .integer => |v| c.integers += v,
            .real => |v| c.quarters += @intFromFloat(v * 4.0), // truncates toward zero
            .true => c.trues += 1,
            .false, .null => {},
        }
    }

    fn add(c: *Counters, d: Counters) void {
        c.objects += d.objects;
        c.arrays += d.arrays;
        c.strings += d.strings;
        c.string_bytes += d.string_bytes;
        c.trues += d.trues;
        c.integers += d.integers;
        c.quarters += d.quarters;
    }
};

/// BENCH_CPU when it holds a positive number, else the processors available.
fn threads() usize {
    if (std.c.getenv("BENCH_CPU")) |v| {
        const t = std.fmt.parseInt(usize, std.mem.span(v), 10) catch 0;
        if (t > 0) return t;
    }
    return std.Thread.getCpuCount() catch 1;
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: u64 = if (args.len > 1) try std.fmt.parseInt(u64, args[1], 10) else 1000;
    const t = threads();
    var text = try document(n);
    defer text.deinit(a);
    // The trees live one after the other in a buffer reserved once: the page allocator maps it
    // without touching it, so only the pages a tree uses become resident.
    const buffer = try std.heap.page_allocator.alloc(u8, tree_factor * @max(text.items.len, 4096));
    defer std.heap.page_allocator.free(buffer);
    var fba = std.heap.FixedBufferAllocator.init(buffer);
    ta = fba.allocator();
    var c: Counters = .{};
    for (0..10) |_| {
        const tree = parse(text.items) catch std.process.fatal("the tree outgrows its buffer of {d} bytes", .{buffer.len});
        c.visit(tree, t);
        fba.reset(); // the whole tree freed at once
    }
    var buf: [256]u8 = undefined;
    const out = try std.fmt.bufPrint(&buf, "bytes={d} objects={d} arrays={d} strings={d} stringBytes={d} trues={d} integers={d} quarters={d}\n", .{
        10 * text.items.len, // the bytes of the 10 analyses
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
