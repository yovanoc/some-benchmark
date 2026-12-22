// binary-trees, multithreaded, the plain algorithm of the multi-thread table (see multi/README.md):
// the single-thread algorithm, the trees of each depth shared between BENCH_CPU std.Threads
// (contiguous blocks) for every depth; each node allocated with std.heap.c_allocator (the C
// malloc, thread-safe) and freed node by node. The compatibility block at the end ports the I/O
// and arguments to the std.Io API of Zig 0.17.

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

fn trees(depth: i32, count: i64, out: *i64) void {
    var c: i64 = 0;
    var i: i64 = 0;
    while (i < count) : (i += 1) {
        const t = make(depth) catch @panic("out of memory");
        c += check(t);
        free(t);
    }
    out.* = c;
}

/// BENCH_CPU (benchmark harness) when it holds a positive number, else the processors available.
fn benchCpu() !usize {
    if (std.c.getenv("BENCH_CPU")) |p| {
        const n = std.fmt.parseInt(usize, std.mem.span(p), 10) catch 0;
        if (n > 0) return n;
    }
    return std.Thread.getCpuCount();
}

fn originalMain() !void {
    const stdout = compatStdout();
    var arg_it = compatArgs();
    _ = arg_it.skip();
    const n: i32 = if (arg_it.next()) |a| try std.fmt.parseInt(i32, a, 10) else 21;
    const nt = try benchCpu();
    const running = try allocator.alloc(std.Thread, nt);
    defer allocator.free(running);
    const checks = try allocator.alloc(i64, nt);
    defer allocator.free(checks);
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
        const ntt: i64 = @intCast(nt);
        for (running, 0..) |*t, k| {
            const kk: i64 = @intCast(k);
            t.* = try std.Thread.spawn(.{}, trees, .{ d, @divTrunc(iterations * (kk + 1), ntt) - @divTrunc(iterations * kk, ntt), &checks[k] });
        }
        for (running) |t| t.join();
        var sum: i64 = 0;
        for (checks) |x| sum += x;
        try stdout.print("{d}\t trees of depth {d}\t check: {d}\n", .{ iterations, d, sum });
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
