// binary-trees, optimized table (see SPEC.md, section 5.4): the single-thread algorithm, with
// - the trees of every depth spread over BENCH_CPU std.Threads that take chunks from an atomic
//   counter (dynamic chunks);
// - the nodes of each tree allocated in a region of the standard library,
//   std.heap.FixedBufferAllocator (one buffer per thread, sized for the deepest tree), reset once
//   the tree is checked. (std.heap.ArenaAllocator is thread-safe in Zig 0.17: an atomic operation
//   per allocation, 4x slower here.) The compatibility block at the end ports the I/O
//   and arguments to the std.Io API of Zig 0.17.

const std = @import("std");

const Node = struct {
    left: ?*Node,
    right: ?*Node,
};

fn make(a: std.mem.Allocator, depth: i32) *Node {
    const n = a.create(Node) catch @panic("out of memory");
    if (depth > 0) {
        n.left = make(a, depth - 1);
        n.right = make(a, depth - 1);
    } else {
        n.left = null;
        n.right = null;
    }
    return n;
}

fn check(n: *const Node) i64 {
    if (n.left) |l| return 1 + check(l) + check(n.right.?);
    return 1;
}

const Chunk = struct { k: usize, count: i64 };

const Shared = struct {
    chunks: []const Chunk,
    next: std.atomic.Value(usize) = .init(0),
    min_depth: i32,
    max_depth: i32,
};

/// Bytes of a buffer that holds a tree of the given depth.
fn treeBytes(depth: i32) usize {
    return (@as(usize, 1) << @intCast(depth + 1)) * @sizeOf(Node);
}

fn worker(sh: *Shared, out: []i64) void {
    const buf = std.heap.page_allocator.alloc(u8, treeBytes(sh.max_depth)) catch @panic("out of memory");
    defer std.heap.page_allocator.free(buf);
    var region = std.heap.FixedBufferAllocator.init(buf);
    const a = region.allocator();
    @memset(out, 0);
    while (true) {
        const i = sh.next.fetchAdd(1, .monotonic);
        if (i >= sh.chunks.len) break;
        const ch = sh.chunks[i];
        const d = sh.min_depth + 2 * @as(i32, @intCast(ch.k));
        var c: i64 = 0;
        var j: i64 = 0;
        while (j < ch.count) : (j += 1) {
            c += check(make(a, d));
            region.reset();
        }
        out[ch.k] += c;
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
    const gpa = std.heap.c_allocator;
    const stdout = compatStdout();
    var arg_it = compatArgs();
    _ = arg_it.skip();
    const n: i32 = if (arg_it.next()) |a| try std.fmt.parseInt(i32, a, 10) else 21;
    const nt = try benchCpu();
    const min_depth: i32 = 4;
    const max_depth: i32 = if (n < min_depth + 2) min_depth + 2 else n;
    const stretch = max_depth + 1;
    const nd: usize = @intCast(@divTrunc(max_depth - min_depth, 2) + 1);

    const main_buf = try std.heap.page_allocator.alloc(u8, treeBytes(stretch));
    defer std.heap.page_allocator.free(main_buf);
    var main_region = std.heap.FixedBufferAllocator.init(main_buf);
    try stdout.print("stretch tree of depth {d}\t check: {d}\n", .{ stretch, check(make(main_region.allocator(), stretch)) });
    main_region.reset();
    const long_lived = make(main_region.allocator(), max_depth);

    var chunks: std.ArrayList(Chunk) = .empty;
    defer chunks.deinit(gpa);
    for (0..nd) |k| {
        const d = min_depth + 2 * @as(i32, @intCast(k));
        const it = @as(i64, 1) << @intCast(max_depth - d + min_depth);
        const cs = @max(1, @divTrunc(it, 8 * @as(i64, @intCast(nt))));
        var done: i64 = 0;
        while (done < it) : (done += cs) try chunks.append(gpa, .{ .k = k, .count = @min(cs, it - done) });
    }
    var sh = Shared{ .chunks = chunks.items, .min_depth = min_depth, .max_depth = max_depth };
    const outs = try gpa.alloc(i64, nt * nd);
    defer gpa.free(outs);
    const running = try gpa.alloc(std.Thread, nt);
    defer gpa.free(running);
    for (running, 0..) |*t, w| t.* = try std.Thread.spawn(.{}, worker, .{ &sh, outs[w * nd .. (w + 1) * nd] });
    for (running) |t| t.join();
    for (0..nd) |k| {
        const d = min_depth + 2 * @as(i32, @intCast(k));
        var sum: i64 = 0;
        for (0..nt) |w| sum += outs[w * nd + k];
        try stdout.print("{d}\t trees of depth {d}\t check: {d}\n", .{ @as(i64, 1) << @intCast(max_depth - d + min_depth), d, sum });
    }
    try stdout.print("long lived tree of depth {d}\t check: {d}\n", .{ max_depth, check(long_lived) });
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
