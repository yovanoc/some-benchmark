// fannkuch-redux, opt table (SPEC.md §5.4, annex A.3): the single's algorithm and arrays (each
// permutation copied into perm and flipped element by element), with family 1 only, a dynamic split:
// the n! permutations, numbered in the single's counting order, are cut into 256 blocks of
// contiguous indices per thread, which T = BENCH_CPU threads (std.Thread.spawn) take one after the
// other from an atomic counter (std.atomic.Value), so that a thread done early takes the blocks
// left. Each block rebuilds the generator state at its first index (factorial number system), as
// the multi does; the sign of a permutation's flips in the checksum follows its global index, and
// the integer sums make the output independent of the split.

const std = @import("std");

const Result = struct { checksum: i64 = 0, max_flips: i32 = 0 };

/// bloc(first, last) of the annex (multi table): the permutations of indices first .. last-1.
fn block(n: usize, first: u64, last: u64) Result {
    var res: Result = .{};
    if (first >= last) return res;
    var perm: [16]i32 = undefined;
    var perm1: [16]i32 = undefined;
    var count: [16]i32 = undefined;
    for (0..n) |i| perm1[i] = @intCast(i);
    var idx = first;
    var f: u64 = 1;
    for (1..n) |i| f *= i;
    var i = n - 1;
    while (i >= 1) : (i -= 1) {
        const d = idx / f;
        idx %= f;
        count[i] = @intCast(i + 1 - d);
        for (0..d) |_| {
            const p0 = perm1[0];
            for (0..i) |j| perm1[j] = perm1[j + 1];
            perm1[i] = p0;
        }
        f /= i;
    }
    var r: usize = 1;
    var p = first;
    while (true) : (p += 1) {
        @memcpy(perm[0..n], perm1[0..n]);
        var flips: i32 = 0;
        while (true) {
            const k: usize = @intCast(perm[0]);
            if (k == 0) break;
            for (0..(k + 1) / 2) |q| std.mem.swap(i32, &perm[q], &perm[k - q]);
            flips += 1;
        }
        res.max_flips = @max(res.max_flips, flips);
        res.checksum += if (p % 2 == 0) flips else -flips;
        if (p + 1 == last) return res;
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

/// Blocks shared by the threads: n, n!, the number of blocks, and the next block to take.
const Blocks = struct { n: usize, total: u64, count: u64, next: std.atomic.Value(u64) = .init(0) };

fn work(blocks: *Blocks, out: *Result) void {
    out.* = .{};
    while (true) {
        const b = blocks.next.fetchAdd(1, .monotonic);
        if (b >= blocks.count) return;
        const res = block(blocks.n, blocks.total * b / blocks.count, blocks.total * (b + 1) / blocks.count);
        out.checksum += res.checksum;
        out.max_flips = @max(out.max_flips, res.max_flips);
    }
}

/// T of the annex: BENCH_CPU when it holds a positive integer, else the logical processors.
fn threadCount(environ: *const std.process.Environ.Map) !u64 {
    if (environ.get("BENCH_CPU")) |s| {
        const t = std.fmt.parseInt(u64, s, 10) catch 0;
        if (t > 0) return t;
    }
    return try std.Thread.getCpuCount();
}

pub fn main(init: std.process.Init) !void {
    var args = init.minimal.args.iterate();
    _ = args.skip();
    const n: usize = if (args.next()) |a| try std.fmt.parseInt(usize, a, 10) else 11;
    const nt = try threadCount(init.environ_map);
    var total: u64 = 1;
    for (2..n + 1) |i| total *= i;
    // 256 blocks per thread: the threads end within one block (1/256 of a share) of each other,
    // and rebuilding the state at a block start costs only a few hundred moves.
    var blocks: Blocks = .{ .n = n, .total = total, .count = 256 * nt };
    const results = try init.gpa.alloc(Result, nt);
    defer init.gpa.free(results);
    const running = try init.gpa.alloc(std.Thread, nt);
    defer init.gpa.free(running);
    for (running, results) |*thread, *res| thread.* = try std.Thread.spawn(.{}, work, .{ &blocks, res });
    for (running) |thread| thread.join();
    var checksum: i64 = 0;
    var max_flips: i32 = 0;
    for (results) |res| {
        checksum += res.checksum;
        max_flips = @max(max_flips, res.max_flips);
    }
    var buffer: [256]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    try stdout.interface.print("{d}\nPfannkuchen({d}) = {d}\n", .{ checksum, n, max_flips });
    try stdout.interface.flush();
}
