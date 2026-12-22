// Virtual threads benchmark, Zig version: Zig has no standard lightweight tasks, so one std.Thread
// per task. n detached threads each yield 10 times (std.Thread.yield), sleep 1 ms, then add their
// index to the sum; main waits on a std.Io.Condition until the counter of finished threads reaches n.
const std = @import("std");
const Io = std.Io;

var lock: Io.Mutex = .init;
var all_done: Io.Condition = .init;
var sum: u64 = 0;
var finished: u64 = 0;

fn task(io: Io, i: u64) void {
    for (0..10) |_| std.Thread.yield() catch {};
    io.sleep(.fromMilliseconds(1), .awake) catch {};
    lock.lockUncancelable(io);
    defer lock.unlock(io);
    sum += i;
    finished += 1;
    all_done.signal(io);
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: u64 = if (args.len > 1) try std.fmt.parseInt(u64, args[1], 10) else 100000;
    for (0..n) |i| (try std.Thread.spawn(.{}, task, .{ io, @as(u64, i) })).detach();
    lock.lockUncancelable(io);
    while (finished < n) all_done.waitUncancelable(io, &lock);
    lock.unlock(io);
    var buf: [64]u8 = undefined;
    const out = try std.fmt.bufPrint(&buf, "virtual threads: {d}, sum: {d}\n", .{ n, sum });
    _ = std.c.write(1, out.ptr, out.len);
}
