// binarytrees, single table (SPEC.md, annex A.2), on one thread. Perfect binary trees whose nodes
// hold their two children and nothing else, one std.heap.c_allocator allocation (the C malloc) per
// node, the node allocated before its children, left then right. check counts the nodes
// recursively; each tree is freed node by node (destroy) as soon as it is checked. A stretch tree of
// depth maxD + 1, then a long-lived tree of depth maxD kept to the end, then 2^(maxD - d + minD)
// trees of each depth d = minD, minD + 2, ..., maxD.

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

pub fn main(init: std.process.Init) !void {
    var args = init.minimal.args.iterate();
    _ = args.skip();
    const n: i32 = if (args.next()) |a| try std.fmt.parseInt(i32, a, 10) else 21;
    const min_depth: i32 = 4;
    const max_depth = @max(min_depth + 2, n);
    const stretch = max_depth + 1;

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
        var c: i64 = 0;
        var i: i64 = 0;
        while (i < it) : (i += 1) {
            const tree = try make(d);
            c += check(tree);
            free(tree);
        }
        try out.print("{d}\t trees of depth {d}\t check: {d}\n", .{ it, d, c });
    }
    try out.print("long lived tree of depth {d}\t check: {d}\n", .{ max_depth, check(long_lived) });
    free(long_lived);
    try out.flush();
}
