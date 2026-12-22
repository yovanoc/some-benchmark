// fannkuch-redux, single-threaded, the plain algorithm shared by every program of the
// single-thread table (see single/README.md): permutations in counting order of single/c/main.c,
// each one copied and flipped element by element; no vector, no shuffle table, no packed integer.
// The compatibility block at the end ports the I/O and arguments to the std.Io API of Zig 0.17.

const std = @import("std");

fn originalMain() !void {
    var arg_it = compatArgs();
    _ = arg_it.skip();
    const n: i32 = if (arg_it.next()) |a| try std.fmt.parseInt(i32, a, 10) else 11;
    const nu: usize = @intCast(n);
    var perm: [16]i32 = @splat(0);
    var perm1: [16]i32 = @splat(0);
    var count: [16]i32 = @splat(0);
    var max_flips: i32 = 0;
    var checksum: i32 = 0;
    var perm_count: i32 = 0;
    var r = n;
    for (0..nu) |i| perm1[i] = @intCast(i);
    while (true) {
        while (r != 1) : (r -= 1) count[@intCast(r - 1)] = r;
        @memcpy(perm[0..nu], perm1[0..nu]);
        var flips: i32 = 0;
        while (true) {
            const k = perm[0];
            if (k == 0) break;
            const k2 = (k + 1) >> 1;
            var i: i32 = 0;
            while (i < k2) : (i += 1) {
                const t = perm[@intCast(i)];
                perm[@intCast(i)] = perm[@intCast(k - i)];
                perm[@intCast(k - i)] = t;
            }
            flips += 1;
        }
        if (flips > max_flips) max_flips = flips;
        checksum += if (@mod(perm_count, 2) == 0) flips else -flips;
        while (true) {
            if (r == n) {
                try compatStdout().print("{d}\nPfannkuchen({d}) = {d}\n", .{ checksum, n, max_flips });
                return;
            }
            const ru: usize = @intCast(r);
            const p0 = perm1[0];
            for (0..ru) |i| perm1[i] = perm1[i + 1];
            perm1[ru] = p0;
            count[ru] -= 1;
            if (count[ru] > 0) break;
            r += 1;
        }
        perm_count += 1;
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
