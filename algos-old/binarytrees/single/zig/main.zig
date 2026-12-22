// binary-trees, single-threaded, the plain algorithm shared by every program of the single-thread
// table (see single/README.md): each node is allocated with std.heap.c_allocator (the C malloc, as the C
// and Rust programs) and each tree is freed node by node, no pool and no arena. The compatibility
// block at the end ports the I/O and arguments to the std.Io API of Zig 0.17.

const std = @import("std");

const allocator = std.heap.c_allocator;

const Node = struct {
    left: ?*Node,
    right: ?*Node,
};

fn make(depth: i32) !*Node {
    const n = try allocator.create(Node);
    if (depth > 0) {
        n.left = try make(depth - 1);
        n.right = try make(depth - 1);
    } else {
        n.left = null;
        n.right = null;
    }
    return n;
}

fn check(n: *const Node) i64 {
    if (n.left) |l| return 1 + check(l) + check(n.right.?);
    return 1;
}

fn free(n: *Node) void {
    if (n.left) |l| {
        free(l);
        free(n.right.?);
    }
    allocator.destroy(n);
}

fn originalMain() !void {
    const stdout = compatStdout();
    var arg_it = compatArgs();
    _ = arg_it.skip();
    const n: i32 = if (arg_it.next()) |a| try std.fmt.parseInt(i32, a, 10) else 21;
    const min_depth: i32 = 4;
    const max_depth: i32 = if (n < min_depth + 2) min_depth + 2 else n;
    const stretch = max_depth + 1;
    const s = try make(stretch);
    try stdout.print("stretch tree of depth {d}\t check: {d}\n", .{ stretch, check(s) });
    free(s);
    const long_lived = try make(max_depth);
    var d = min_depth;
    while (d <= max_depth) : (d += 2) {
        const iterations = @as(i64, 1) << @intCast(max_depth - d + min_depth);
        var c: i64 = 0;
        var i: i64 = 0;
        while (i < iterations) : (i += 1) {
            const t = try make(d);
            c += check(t);
            free(t);
        }
        try stdout.print("{d}\t trees of depth {d}\t check: {d}\n", .{ iterations, d, c });
    }
    try stdout.print("long lived tree of depth {d}\t check: {d}\n", .{ max_depth, check(long_lived) });
    free(long_lived);
}

// ---- Adaptation: Zig 0.17 compatibility (std.Io replaces std.io and std.process.args) ----
var compat_io: std.Io = undefined;
var compat_args: []const [:0]const u8 = &.{};
var compat_stdout_buffer: [1 << 16]u8 = undefined;
var compat_stdout_writer: std.Io.File.Writer = undefined;

const CompatArgs = struct {
    i: usize = 0,
    fn skip(self: *CompatArgs) bool {
        if (self.i >= compat_args.len) return false;
        self.i += 1;
        return true;
    }
    fn next(self: *CompatArgs) ?[:0]const u8 {
        if (self.i >= compat_args.len) return null;
        self.i += 1;
        return compat_args[self.i - 1];
    }
};

fn compatArgs() CompatArgs {
    return .{};
}

fn compatStdout() *std.Io.Writer {
    return &compat_stdout_writer.interface;
}

pub fn main(init: std.process.Init) !void {
    compat_io = init.io;
    compat_args = try init.minimal.args.toSlice(init.arena.allocator());
    compat_stdout_writer = std.Io.File.stdout().writerStreaming(init.io, &compat_stdout_buffer);
    try originalMain();
    try compat_stdout_writer.interface.flush();
}
