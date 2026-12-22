// mandelbrot, langage pur, multi (SPEC.md, annex A.8): the single algorithm (each pixel iterated on
// its own in scalar 64-bit floating point, at most 50 iterations, escape test after each one, 8
// pixels per byte) with the rows split into T = BENCH_CPU (default: the logical processors) static
// contiguous blocks: thread t (std.Thread.spawn, then join) computes rows n*t/T to n*(t+1)/T - 1
// straight into the image kept in memory, which the main thread then writes at once after the
// header, through the stdout writer with the 64 KiB buffer SPEC.md sets for Zig 0.17.

const std = @import("std");

const ITERATIONS = 50;

fn rows(n: usize, first: usize, last: usize, image: []u8) void {
    const row_bytes = (n + 7) / 8;
    const inv = 2.0 / @as(f64, @floatFromInt(n));
    for (first..last) |y| {
        const row = image[y * row_bytes .. (y + 1) * row_bytes];
        const ci = @as(f64, @floatFromInt(y)) * inv - 1.0;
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
    }
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: usize = if (args.len > 1) try std.fmt.parseInt(usize, args[1], 10) else 200;
    const bench_cpu = if (init.environ_map.get("BENCH_CPU")) |s| std.fmt.parseInt(usize, s, 10) catch 0 else 0;
    const nt = if (bench_cpu > 0) bench_cpu else try std.Thread.getCpuCount();
    const allocator = std.heap.c_allocator;
    const image = try allocator.alloc(u8, n * ((n + 7) / 8));
    defer allocator.free(image);
    @memset(image, 0);
    const running = try allocator.alloc(std.Thread, nt);
    defer allocator.free(running);
    for (running, 0..) |*t, k| t.* = try std.Thread.spawn(.{}, rows, .{ n, n * k / nt, n * (k + 1) / nt, image });
    for (running) |t| t.join();
    var buffer: [1 << 16]u8 = undefined;
    var writer = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const out = &writer.interface;
    try out.print("P4\n{d} {d}\n", .{ n, n });
    try out.writeAll(image);
    try out.flush();
}
