// spectral-norm, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table, each
// matrix-vector product split into BENCH_CPU blocks of contiguous rows, one std.Thread per block,
// spawned then joined for every product. The language has no thread pool to offer here beyond what
// the multi-thread program uses, and the rows all cost the same: the program is the one of the
// multi-thread table. The compatibility block at the end ports the I/O and arguments to the std.Io
// API of Zig 0.17.

const std = @import("std");

fn a(i: usize, j: usize) f64 {
    return 1.0 / @as(f64, @floatFromInt((i + j) * (i + j + 1) / 2 + i + 1));
}

fn rows(v: []const f64, out: []f64, first: usize, last: usize, transposed: bool) void {
    for (first..last) |i| {
        var s: f64 = 0;
        for (v, 0..) |x, j| s += (if (transposed) a(j, i) else a(i, j)) * x;
        out[i] = s;
    }
}

fn product(running: []std.Thread, v: []const f64, out: []f64, transposed: bool) !void {
    const n = v.len;
    const nt = running.len;
    for (running, 0..) |*t, k| {
        t.* = try std.Thread.spawn(.{}, rows, .{ v, out, n * k / nt, n * (k + 1) / nt, transposed });
    }
    for (running) |t| t.join();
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
    const n = try get_n();
    const allocator = std.heap.c_allocator;
    const running = try allocator.alloc(std.Thread, try benchCpu());
    defer allocator.free(running);
    const u = try allocator.alloc(f64, n);
    defer allocator.free(u);
    const v = try allocator.alloc(f64, n);
    defer allocator.free(v);
    const tmp = try allocator.alloc(f64, n);
    defer allocator.free(tmp);
    @memset(u, 1);
    @memset(v, 0);
    @memset(tmp, 0);
    for (0..10) |_| {
        try product(running, u, tmp, false);
        try product(running, tmp, v, true);
        try product(running, v, tmp, false);
        try product(running, tmp, u, true);
    }
    var vbv: f64 = 0;
    var vv: f64 = 0;
    for (u, v) |x, y| {
        vbv += x * y;
        vv += y * y;
    }
    const stdout = compatStdout();
    try stdout.print("{d:.9}\n", .{std.math.sqrt(vbv / vv)});
}

fn get_n() !usize {
    var arg_it = compatArgs();
    _ = arg_it.skip();
    const arg = arg_it.next() orelse return 5500;
    return try std.fmt.parseInt(usize, arg, 10);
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
