// binarytrees, multi table (SPEC.md, annex A.2): the single's algorithm and trees (one
// std.heap.c_allocator allocation per node, the node before its children, each tree freed node by
// node as soon as it is checked). The stretch tree and the long-lived tree are made on the main
// thread; the 2^(maxD - d + minD) trees of each depth are split into T contiguous static blocks,
// thread t making it*(t+1)/T - it*t/T of them, on T std.Thread created then joined at every depth.
// T = BENCH_CPU, else the number of logical processors.

const std = @import("std");

const allocator = std.heap.c_allocator;

const Node = struct {
    left: ?*Node,
    right: ?*Node,
};

fn make(d: i32) !*Node {
    const n = try allocator.create(Node);
    if (d > 0) {
        n.left = try make(d - 1);
        n.right = try make(d - 1);
    } else {
        n.* = .{ .left = null, .right = null };
    }
    return n;
}

fn check(n: *const Node) i64 {
    const left = n.left orelse return 1;
    return 1 + check(left) + check(n.right.?);
}

fn free(n: *Node) void {
    if (n.left) |left| {
        free(left);
        free(n.right.?);
    }
    allocator.destroy(n);
}

fn trees(d: i32, count: i64, sum: *i64) void {
    var c: i64 = 0;
    var i: i64 = 0;
    while (i < count) : (i += 1) {
        const t = make(d) catch @panic("out of memory");
        c += check(t);
        free(t);
    }
    sum.* = c;
}

fn threadCount(environ: *const std.process.Environ.Map) !usize {
    if (environ.get("BENCH_CPU")) |s| {
        const t = std.fmt.parseInt(usize, s, 10) catch 0;
        if (t > 0) return t;
    }
    return std.Thread.getCpuCount();
}

pub fn main(init: std.process.Init) !void {
    var args = init.minimal.args.iterate();
    _ = args.skip();
    const n: i32 = if (args.next()) |a| try std.fmt.parseInt(i32, a, 10) else 21;
    const nt = try threadCount(init.environ_map);
    const min_depth: i32 = 4;
    const max_depth = @max(min_depth + 2, n);
    const stretch = max_depth + 1;
    const threads = try allocator.alloc(std.Thread, nt);
    defer allocator.free(threads);
    const sums = try allocator.alloc(i64, nt);
    defer allocator.free(sums);

    var stdout_buffer: [1 << 16]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writerStreaming(init.io, &stdout_buffer);
    const out = &stdout_writer.interface;

    const t = try make(stretch);
    try out.print("stretch tree of depth {d}\t check: {d}\n", .{ stretch, check(t) });
    free(t);

    const long_lived = try make(max_depth);
    var d = min_depth;
    while (d <= max_depth) : (d += 2) {
        const it = @as(i64, 1) << @intCast(max_depth - d + min_depth);
        const total: i64 = @intCast(nt);
        for (threads, sums, 0..) |*thread, *sum, k| {
            const i: i64 = @intCast(k);
            thread.* = try std.Thread.spawn(.{}, trees, .{ d, @divTrunc(it * (i + 1), total) - @divTrunc(it * i, total), sum });
        }
        // Every thread joined before any sum is read.
        for (threads) |thread| thread.join();
        var c: i64 = 0;
        for (sums) |sum| c += sum;
        try out.print("{d}\t trees of depth {d}\t check: {d}\n", .{ it, d, c });
    }
    try out.print("long lived tree of depth {d}\t check: {d}\n", .{ max_depth, check(long_lived) });
    free(long_lived);
    try out.flush();
}
