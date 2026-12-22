// Optimized table (see SPEC.md, section 5.4): the program of the multi-thread table. The 16 x BENCH_CPU
// blocks taken dynamically from an atomic counter measured slower on this input (1.89 s against
// 1.85 s), and an optimized program is never slower than the single and multi programs of its
// language.
//
// fannkuch-redux, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the n! permutations, in the counting order of the single-thread program,
// split into BENCH_CPU contiguous blocks of indices, one std.Thread per block; each thread rebuilds
// the generator state at the start of its block (factorial number system). The compatibility
// block at the end ports the I/O and arguments to the std.Io API of Zig 0.17.

const std = @import("std");

const Result = struct { checksum: i64 = 0, max_flips: i32 = 0 };

fn block(n: usize, first: i64, last: i64, out: *Result) void {
    out.* = .{};
    if (first >= last) return;
    var perm: [16]i32 = @splat(0);
    var perm1: [16]i32 = @splat(0);
    var count: [16]i32 = @splat(0);
    for (0..n) |i| perm1[i] = @intCast(i);
    var idx = first;
    var f: i64 = 1;
    for (1..n) |i| f *= @intCast(i);
    var i: usize = n - 1;
    while (i > 0) : (i -= 1) {
        const d = @divTrunc(idx, f);
        idx = @rem(idx, f);
        count[i] = @as(i32, @intCast(i + 1)) - @as(i32, @intCast(d));
        var s: i64 = 0;
        while (s < d) : (s += 1) {
            const p0 = perm1[0];
            for (0..i) |j| perm1[j] = perm1[j + 1];
            perm1[i] = p0;
        }
        f = @divTrunc(f, @as(i64, @intCast(i)));
    }
    var r: usize = 1;
    var p = first;
    while (true) : (p += 1) {
        @memcpy(perm[0..n], perm1[0..n]);
        var flips: i32 = 0;
        var k: usize = @intCast(perm[0]);
        while (k != 0) {
            const k2 = (k + 1) >> 1;
            for (0..k2) |q| std.mem.swap(i32, &perm[q], &perm[k - q]);
            flips += 1;
            k = @intCast(perm[0]);
        }
        out.max_flips = @max(out.max_flips, flips);
        out.checksum += if (@rem(p, 2) == 0) flips else -flips;
        if (p + 1 == last) return;
        while (true) {
            const p0 = perm1[0];
            for (0..r) |q| perm1[q] = perm1[q + 1];
            perm1[r] = p0;
            count[r] -= 1;
            if (count[r] > 0) break;
            r += 1;
        }
        while (r != 1) : (r -= 1) count[r - 1] = @intCast(r);
    }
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
    var arg_it = compatArgs();
    _ = arg_it.skip();
    const n: usize = if (arg_it.next()) |a| try std.fmt.parseInt(usize, a, 10) else 11;
    const nt = try benchCpu();
    const allocator = std.heap.c_allocator;
    const running = try allocator.alloc(std.Thread, nt);
    defer allocator.free(running);
    const results = try allocator.alloc(Result, nt);
    defer allocator.free(results);
    var total: i64 = 1;
    for (2..n + 1) |i| total *= @intCast(i);
    const ntt: i64 = @intCast(nt);
    for (running, 0..) |*t, k| {
        const kk: i64 = @intCast(k);
        t.* = try std.Thread.spawn(.{}, block, .{ n, @divTrunc(total * kk, ntt), @divTrunc(total * (kk + 1), ntt), &results[k] });
    }
    for (running) |t| t.join();
    var checksum: i64 = 0;
    var max_flips: i32 = 0;
    for (results) |res| {
        checksum += res.checksum;
        max_flips = @max(max_flips, res.max_flips);
    }
    const stdout = compatStdout();
    try stdout.print("{d}\nPfannkuchen({d}) = {d}\n", .{ checksum, n, max_flips });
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
