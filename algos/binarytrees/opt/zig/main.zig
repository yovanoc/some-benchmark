// binarytrees, opt table (SPEC.md §5.4): the single's algorithm and trees (nodes holding their two
// children and nothing else, the node allocated before its children, left then right, each tree
// freed as soon as it is checked), with two families:
// - 1, parallelism: T std.Thread, the main thread among them, take tasks one by one from an atomic
//   counter: the stretch tree, then blocks of about it / 8T trees of each depth, deepest first. The
//   main thread first makes and checks the long-lived tree, kept to the end.
// - 7, arenas: each thread allocates its nodes in its own std.heap.FixedBufferAllocator, whose
//   buffer holds a stretch tree, and frees each tree at once by reset() as soon as it is checked;
//   the long-lived tree has a FixedBufferAllocator of its own, freed at the end. (The
//   std.heap.ArenaAllocator of Zig 0.17 is thread-safe: an atomic operation per node.)
// T = BENCH_CPU, else the number of logical processors.

const std = @import("std");

const Arena = std.heap.FixedBufferAllocator;

const Node = struct {
    left: ?*Node,
    right: ?*Node,
};

/// Bytes of a tree of depth d: 2^(d+1) - 1 nodes.
fn treeBytes(d: i32) usize {
    return ((@as(usize, 2) << @intCast(d)) - 1) * @sizeOf(Node);
}

fn make(arena: *Arena, d: i32) *Node {
    const n = arena.allocator().create(Node) catch @panic("arena too small");
    if (d > 0) {
        n.left = make(arena, d - 1);
        n.right = make(arena, d - 1);
    } else {
        n.* = .{ .left = null, .right = null };
    }
    return n;
}

fn check(n: *const Node) i64 {
    const left = n.left orelse return 1;
    return 1 + check(left) + check(n.right.?);
}

const Task = struct {
    depth: i32,
    count: i64,
    slot: usize, // 0: the stretch tree; 1 + k: the trees of depth minD + 2k
};

const Shared = struct {
    tasks: []const Task,
    next: std.atomic.Value(usize) = .init(0),
    sums: []std.atomic.Value(i64),
    arena_bytes: usize,
};

fn worker(sh: *Shared) void {
    const buffer = std.heap.page_allocator.alloc(u8, sh.arena_bytes) catch @panic("out of memory");
    defer std.heap.page_allocator.free(buffer);
    var arena: Arena = .init(buffer);
    while (true) {
        const i = sh.next.fetchAdd(1, .monotonic);
        if (i >= sh.tasks.len) return;
        const task = sh.tasks[i];
        var c: i64 = 0;
        var j: i64 = 0;
        while (j < task.count) : (j += 1) {
            c += check(make(&arena, task.depth));
            arena.reset();
        }
        _ = sh.sums[task.slot].fetchAdd(c, .monotonic);
    }
}

fn threadCount(environ: *const std.process.Environ.Map) !usize {
    if (environ.get("BENCH_CPU")) |s| {
        const t = std.fmt.parseInt(usize, s, 10) catch 0;
        if (t > 0) return t;
    }
    return std.Thread.getCpuCount();
}

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    var args = init.minimal.args.iterate();
    _ = args.skip();
    const n: i32 = if (args.next()) |a| try std.fmt.parseInt(i32, a, 10) else 21;
    const nt = try threadCount(init.environ_map);
    const min_depth: i32 = 4;
    const max_depth = @max(min_depth + 2, n);
    const stretch = max_depth + 1;
    const nd: usize = @intCast(@divTrunc(max_depth - min_depth, 2) + 1);

    var tasks: std.ArrayList(Task) = .empty;
    defer tasks.deinit(gpa);
    try tasks.append(gpa, .{ .depth = stretch, .count = 1, .slot = 0 });
    var k = nd;
    while (k > 0) {
        k -= 1;
        const d = min_depth + 2 * @as(i32, @intCast(k));
        const it = @as(i64, 1) << @intCast(max_depth - d + min_depth);
        const size = @max(1, @divTrunc(it, 8 * @as(i64, @intCast(nt))));
        var done: i64 = 0;
        while (done < it) : (done += size) try tasks.append(gpa, .{ .depth = d, .count = @min(size, it - done), .slot = 1 + k });
    }
    const sums = try gpa.alloc(std.atomic.Value(i64), 1 + nd);
    defer gpa.free(sums);
    @memset(sums, .init(0));
    var sh: Shared = .{ .tasks = tasks.items, .sums = sums, .arena_bytes = treeBytes(stretch) };

    const threads = try gpa.alloc(std.Thread, nt - 1);
    defer gpa.free(threads);
    for (threads) |*thread| thread.* = try std.Thread.spawn(.{}, worker, .{&sh});
    const long_lived_buffer = try std.heap.page_allocator.alloc(u8, treeBytes(max_depth));
    defer std.heap.page_allocator.free(long_lived_buffer);
    var long_lived_arena: Arena = .init(long_lived_buffer);
    const long_lived = make(&long_lived_arena, max_depth);
    const long_lived_check = check(long_lived);
    worker(&sh);
    for (threads) |thread| thread.join();

    var stdout_buffer: [1 << 16]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writerStreaming(init.io, &stdout_buffer);
    const out = &stdout_writer.interface;
    try out.print("stretch tree of depth {d}\t check: {d}\n", .{ stretch, sums[0].load(.monotonic) });
    for (0..nd) |i| {
        const d = min_depth + 2 * @as(i32, @intCast(i));
        const it = @as(i64, 1) << @intCast(max_depth - d + min_depth);
        try out.print("{d}\t trees of depth {d}\t check: {d}\n", .{ it, d, sums[1 + i].load(.monotonic) });
    }
    try out.print("long lived tree of depth {d}\t check: {d}\n", .{ max_depth, long_lived_check });
    try out.flush();
}
