// mandelbrot, langage pur, single (SPEC.md, annex A.8): an n x n bitmap of the Mandelbrot set,
// written as a binary PBM. Each pixel c = (x * inv - 1.5, y * inv - 1.0), inv = 2 / n, is iterated
// on its own in scalar 64-bit floating point, z = z^2 + c from z = 0, at most 50 times, with the
// escape test after each iteration; a pixel still inside sets its bit in the row (leftmost pixel in
// the most significant bit). One thread; each row goes through the buffered stdout writer, with
// the 64 KiB buffer SPEC.md sets for Zig 0.17, as soon as it is computed.

const std = @import("std");

const ITERATIONS = 50;

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: usize = if (args.len > 1) try std.fmt.parseInt(usize, args[1], 10) else 200;
    const row_bytes = (n + 7) / 8;
    const inv = 2.0 / @as(f64, @floatFromInt(n));
    const row = try std.heap.c_allocator.alloc(u8, row_bytes);
    defer std.heap.c_allocator.free(row);
    var buffer: [1 << 16]u8 = undefined;
    var writer = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const out = &writer.interface;
    try out.print("P4\n{d} {d}\n", .{ n, n });
    for (0..n) |y| {
        const ci = @as(f64, @floatFromInt(y)) * inv - 1.0;
        @memset(row, 0);
        for (0..n) |x| {
            const cr = @as(f64, @floatFromInt(x)) * inv - 1.5;
            var zr: f64 = 0.0;
            var zi: f64 = 0.0;
            var tr: f64 = 0.0;
            var ti: f64 = 0.0;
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
    try out.flush();
}
