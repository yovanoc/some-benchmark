// Thread ring, Zig version: Zig has no standard lightweight tasks, so one std.Thread per task. 503
// threads linked by channels of capacity 1 (a slot, a std.Io.Mutex and a std.Io.Condition) pass a
// token n times; the thread that receives 0 is written.
const std = @import("std");
const Io = std.Io;

const ring = 503;

const Chan = struct {
    lock: Io.Mutex = .init,
    changed: Io.Condition = .init, // one reader and one writer: the slot is either full or empty
    full: bool = false,
    value: u32 = 0,

    fn take(c: *Chan, io: Io) u32 {
        c.lock.lockUncancelable(io);
        defer c.lock.unlock(io);
        while (!c.full) c.changed.waitUncancelable(io, &c.lock);
        c.full = false;
        c.changed.signal(io);
        return c.value;
    }

    fn put(c: *Chan, io: Io, v: u32) void {
        c.lock.lockUncancelable(io);
        defer c.lock.unlock(io);
        while (c.full) c.changed.waitUncancelable(io, &c.lock);
        c.value = v;
        c.full = true;
        c.changed.signal(io);
    }
};

var chans: [ring]Chan = @splat(.{});
var done: Chan = .{};

// Thread i reads channel i and writes channel i + 1; its number is i + 1.
fn task(io: Io, i: u32) void {
    while (true) {
        const token = chans[i].take(io);
        if (token == 0) return done.put(io, i + 1);
        chans[(i + 1) % ring].put(io, token - 1);
    }
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: u32 = if (args.len > 1) try std.fmt.parseInt(u32, args[1], 10) else 5000000;
    for (0..ring) |i| (try std.Thread.spawn(.{}, task, .{ io, @as(u32, @intCast(i)) })).detach();
    chans[0].put(io, n);
    var buf: [16]u8 = undefined;
    const out = try std.fmt.bufPrint(&buf, "{d}\n", .{done.take(io)});
    _ = std.c.write(1, out.ptr, out.len);
    std.process.exit(0); // the other threads stay blocked on their channel
}
