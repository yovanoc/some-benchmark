// bignums, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// 6000!, fib(100000), sqrt(2) and e to 1000 decimals on multiprecision integers (Newton and a
// fixed-point series), each converted to decimal text, the whole repeated r times, with the
// multiprecision integers of the standard library (std.math.big.int.Managed).

const std = @import("std");
const Big = std.math.big.int.Managed;
const allocator = std.heap.c_allocator;

fn text(x: *const Big) ![]u8 {
    return x.toString(allocator, 10, .lower);
}

fn decimals(name: []const u8, t: []const u8) ![]u8 {
    return std.fmt.allocPrint(allocator, "{s}: {s}.{s} ... {s}", .{ name, t[0..1], t[1..11], t[t.len - 20 ..] });
}

fn power10(e: u32) !Big {
    var ten = try Big.initSet(allocator, 10);
    defer ten.deinit();
    var r = try Big.init(allocator);
    try r.pow(&ten, e);
    return r;
}

fn factorial() ![]u8 {
    var f = try Big.initSet(allocator, 1);
    defer f.deinit();
    var k = try Big.init(allocator);
    defer k.deinit();
    for (2..6001) |i| {
        try k.set(i);
        try f.mul(&f, &k);
    }
    const t = try text(&f);
    defer allocator.free(t);
    var sum: u64 = 0;
    for (t) |c| sum += c - '0';
    return std.fmt.allocPrint(allocator, "6000!: {d} digits, sum {d}", .{ t.len, sum });
}

fn fibonacci() ![]u8 {
    var a = try Big.initSet(allocator, 0);
    defer a.deinit();
    var b = try Big.initSet(allocator, 1);
    defer b.deinit();
    var c = try Big.init(allocator);
    defer c.deinit();
    for (0..100000) |_| {
        try c.add(&a, &b);
        try a.copy(b.toConst());
        try b.copy(c.toConst());
    }
    const t = try text(&a);
    defer allocator.free(t);
    return std.fmt.allocPrint(allocator, "fib(100000): {d} digits, last {s}", .{ t.len, t[t.len - 20 ..] });
}

fn sqrt2() ![]u8 {
    var small = try Big.initSet(allocator, 2);
    defer small.deinit();
    var s = try power10(2000);
    defer s.deinit();
    try s.mul(&s, &small);
    var x = try power10(999);
    defer x.deinit();
    try small.set(14);
    try x.mul(&x, &small);
    try small.set(2);
    var q = try Big.init(allocator);
    defer q.deinit();
    var rem = try Big.init(allocator);
    defer rem.deinit();
    for (0..12) |_| {
        try q.divTrunc(&rem, &s, &x);
        try x.add(&x, &q);
        try x.divTrunc(&rem, &x, &small);
    }
    const t = try text(&x);
    defer allocator.free(t);
    return decimals("sqrt(2)", t);
}

fn euler() ![]u8 {
    var term = try power10(1010);
    defer term.deinit();
    var e = try Big.init(allocator);
    defer e.deinit();
    try e.copy(term.toConst());
    var k = try Big.init(allocator);
    defer k.deinit();
    var rem = try Big.init(allocator);
    defer rem.deinit();
    for (1..460) |i| {
        try k.set(i);
        try term.divTrunc(&rem, &term, &k);
        try e.add(&e, &term);
    }
    var scale = try power10(10);
    defer scale.deinit();
    try e.divTrunc(&rem, &e, &scale);
    const t = try text(&e);
    defer allocator.free(t);
    return decimals("e", t);
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const r: usize = if (args.len > 1) try std.fmt.parseInt(usize, args[1], 10) else 1;
    var lines: [4][]u8 = .{ &.{}, &.{}, &.{}, &.{} };
    for (0..r) |_| {
        for (lines) |l| allocator.free(l);
        lines = .{ try factorial(), try fibonacci(), try sqrt2(), try euler() };
    }
    var buffer: [4096]u8 = undefined;
    var writer = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const out = &writer.interface;
    for (lines) |l| try out.print("{s}\n", .{l});
    try out.flush();
}
