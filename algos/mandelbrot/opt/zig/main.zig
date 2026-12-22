// mandelbrot, langage pur, opt (SPEC.md, annex A.8 and §5.4): the single algorithm (each pixel
// iterated on its own in scalar 64-bit floating point, at most 50 iterations, escape test after
// each one, 8 pixels per byte) on standard threads with a dynamic split (§5.4, family 1): the
// image, kept in memory, is cut into 64 * T blocks of contiguous rows, and T = BENCH_CPU threads
// (default: the logical processors; std.Thread.spawn, then join) take them one at a time from an
// atomic counter, so the heavy rows across the middle of the set are shared out instead of falling
// to the middle blocks of the multi's static split. The main thread then writes the image row by
// row through the stdout writer with the 64 KiB buffer SPEC.md sets for Zig 0.17, as the single does.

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

/// Takes blocks of rows from the shared counter until none is left.
fn worker(n: usize, blocks: usize, next: *std.atomic.Value(usize), image: []u8) void {
    while (true) {
        const b = next.fetchAdd(1, .monotonic);
        if (b >= blocks) return;
        rows(n, n * b / blocks, n * (b + 1) / blocks, image);
    }
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: usize = if (args.len > 1) try std.fmt.parseInt(usize, args[1], 10) else 200;
    const bench_cpu = if (init.environ_map.get("BENCH_CPU")) |s| std.fmt.parseInt(usize, s, 10) catch 0 else 0;
    const nt = if (bench_cpu > 0) bench_cpu else try std.Thread.getCpuCount();
    const row_bytes = (n + 7) / 8;
    const allocator = std.heap.c_allocator;
    const image = try allocator.alloc(u8, n * row_bytes);
    defer allocator.free(image);
    @memset(image, 0);
    const running = try allocator.alloc(std.Thread, nt);
    defer allocator.free(running);
    var next = std.atomic.Value(usize).init(0);
    for (running) |*t| t.* = try std.Thread.spawn(.{}, worker, .{ n, 64 * nt, &next, image });
    for (running) |t| t.join();
    var buffer: [1 << 16]u8 = undefined;
    var writer = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const out = &writer.interface;
    try out.print("P4\n{d} {d}\n", .{ n, n });
    for (0..n) |y| try out.writeAll(image[y * row_bytes .. (y + 1) * row_bytes]);
    try out.flush();
}
