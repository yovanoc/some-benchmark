// mandelbrot, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// each pixel iterated on its own in scalar 64-bit floating point, at most 50 iterations with an
// escape test after each one, 8 pixels packed per byte, each row written through the buffered
// stdout writer of the compatibility block at the end (Zig 0.17 std.Io, 64 KiB buffer).

const std = @import("std");

const ITERATIONS = 50;

fn originalMain() !void {
    var arg_it = compatArgs();
    _ = arg_it.skip();
    const n: usize = if (arg_it.next()) |a| try std.fmt.parseInt(usize, a, 10) else 200;
    const row_bytes = (n + 7) / 8;
    const inv = 2.0 / @as(f64, @floatFromInt(n));
    const row = try std.heap.c_allocator.alloc(u8, row_bytes);
    defer std.heap.c_allocator.free(row);
    const out = compatStdout();
    try out.print("P4\n{d} {d}\n", .{ n, n });
    for (0..n) |y| {
        const ci = @as(f64, @floatFromInt(y)) * inv - 1.0;
        @memset(row, 0);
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
        try out.writeAll(row);
    }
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
