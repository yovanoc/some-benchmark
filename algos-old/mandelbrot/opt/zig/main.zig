// mandelbrot, optimized table (see SPEC.md, section 5.4), the multi-thread algorithm: the single-thread
// algorithm on blocks of contiguous rows (64 per thread) taken dynamically by BENCH_CPU std.Threads
// from an atomic counter, the image kept in memory and written once all the threads are joined,
// through the stdout writer of the compatibility block at the end (Zig 0.17 std.Io).

const std = @import("std");

const ITERATIONS = 50;

/// Takes blocks of rows from the shared counter until none is left.
fn worker(n: usize, blocks: usize, next: *std.atomic.Value(usize), image: []u8) void {
    while (true) {
        const b = next.fetchAdd(1, .monotonic);
        if (b >= blocks) return;
        rows(n, n * b / blocks, n * (b + 1) / blocks, image);
    }
}

fn rows(n: usize, first: usize, last: usize, image: []u8) void {
    const row_bytes = (n + 7) / 8;
    const inv = 2.0 / @as(f64, @floatFromInt(n));
    for (first..last) |y| {
        const row = image[y * row_bytes .. (y + 1) * row_bytes];
        const ci = @as(f64, @floatFromInt(y)) * inv - 1.0;
        for (0..n) |x| {
            const cr = @as(f64, @floatFromInt(x)) * inv - 1.5;
            var zr: f64 = 0;
            var zi: f64 = 0;
            var tr: f64 = 0;
            var ti: f64 = 0;
            var i: u32 = 0;
            while (i < ITERATIONS and tr + ti <= 4.0) : (i += 1) {
                zi = 2.0 * zr * zi + ci;
                zr = tr - ti + cr;
                tr = zr * zr;
                ti = zi * zi;
            }
            if (tr + ti <= 4.0) row[x / 8] |= @as(u8, 0x80) >> @intCast(x % 8);
        }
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
    const n: usize = if (arg_it.next()) |a| try std.fmt.parseInt(usize, a, 10) else 200;
    const allocator = std.heap.c_allocator;
    const image = try allocator.alloc(u8, (n + 7) / 8 * n);
    defer allocator.free(image);
    @memset(image, 0);
    const running = try allocator.alloc(std.Thread, try benchCpu());
    defer allocator.free(running);
    const nt = running.len;
    var next = std.atomic.Value(usize).init(0);
    for (running) |*t| t.* = try std.Thread.spawn(.{}, worker, .{ n, 64 * nt, &next, image });
    for (running) |t| t.join();
    const out = compatStdout();
    try out.print("P4\n{d} {d}\n", .{ n, n });
    try out.writeAll(image);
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
