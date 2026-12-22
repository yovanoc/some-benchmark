// fannkuch-redux, single table (SPEC.md, annex A.3), one thread: the n! permutations of 0..n-1 in
// the counting order of the annex (perm1 rotated by the counters count), one by one; each is copied
// into perm and its prefix perm[0..k], k = perm[0], reversed element by element until perm[0] is 0.
// Prints the checksum (flips added for even permutation indices, subtracted for odd ones) and the
// maximum number of flips.

const std = @import("std");

pub fn main(init: std.process.Init) !void {
    var args = init.minimal.args.iterate();
    _ = args.skip();
    const n: usize = if (args.next()) |a| try std.fmt.parseInt(usize, a, 10) else 11;
    var perm: [16]i32 = undefined;
    var perm1: [16]i32 = undefined;
    var count: [16]i32 = undefined;
    var max_flips: i32 = 0;
    var checksum: i32 = 0;
    var perm_count: u64 = 0;
    var r = n;
    for (0..n) |i| perm1[i] = @intCast(i);
    while (true) {
        while (r != 1) : (r -= 1) count[r - 1] = @intCast(r);
        @memcpy(perm[0..n], perm1[0..n]);
        var flips: i32 = 0;
        while (true) {
            const k: usize = @intCast(perm[0]);
            if (k == 0) break;
            for (0..(k + 1) / 2) |i| std.mem.swap(i32, &perm[i], &perm[k - i]);
            flips += 1;
        }
        max_flips = @max(max_flips, flips);
        checksum += if (perm_count % 2 == 0) flips else -flips;
        while (true) {
            if (r == n) {
                var buffer: [256]u8 = undefined;
                var stdout = std.Io.File.stdout().writerStreaming(init.io, &buffer);
                try stdout.interface.print("{d}\nPfannkuchen({d}) = {d}\n", .{ checksum, n, max_flips });
                try stdout.interface.flush();
                return;
            }
            const p0 = perm1[0];
            for (0..r) |i| perm1[i] = perm1[i + 1];
            perm1[r] = p0;
            count[r] -= 1;
            if (count[r] > 0) break;
            r += 1;
        }
        perm_count += 1;
    }
}
