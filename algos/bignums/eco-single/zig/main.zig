// bignums, eco-single (SPEC.md, annex A.1): four computations on std.math.big.int.Managed, the
// multiprecision integers of Zig's standard library, each converted to decimal text by the library
// (toString): 6000! (f = f * k for k = 2..6000), fib(100000) ((a, b) = (b, a + b): add, then swap),
// sqrt(2) to 1000 decimals (s = 2 * 10^2000, x = 14 * 10^999, twelve Newton steps
// x = (x + s / x) / 2) and e to 1000 decimals (term = 10^1010, e = term, then term = term / k and
// e = e + term for k = 1..459, and e = e / 10^10), with truncated divisions (divTrunc). Managed
// has no multiplication or division by a machine integer: a small factor or divisor is a Managed
// too. The four run r times on one thread; the lines of the last round are printed, then the total
// length of the 4r decimal texts.

const std = @import("std");
const Big = std.math.big.int.Managed;
const allocator = std.heap.c_allocator;

/// 10^n.
fn power10(n: u32) !Big {
    var ten = try Big.initSet(allocator, 10);
    defer ten.deinit();
    var x = try Big.init(allocator);
    try x.pow(&ten, n);
    return x;
}

/// The line of a computation and the length of its decimal text.
const Line = struct { text: []u8, digits: usize };

fn decimals(name: []const u8, t: []const u8) !Line {
    return .{
        .text = try std.fmt.allocPrint(allocator, "{s}: {s}.{s} ... {s}", .{ name, t[0..1], t[1..11], t[t.len - 20 ..] }),
        .digits = t.len,
    };
}

fn factorial() !Line {
    var f = try Big.initSet(allocator, 1);
    defer f.deinit();
    var k = try Big.init(allocator);
    defer k.deinit();
    for (2..6001) |i| {
        try k.set(i);
        try f.mul(&f, &k);
    }
    const t = try f.toString(allocator, 10, .lower);
    defer allocator.free(t);
    var sum: usize = 0;
    for (t) |c| sum += c - '0';
    return .{ .text = try std.fmt.allocPrint(allocator, "6000!: {d} digits, sum {d}", .{ t.len, sum }), .digits = t.len };
}

fn fibonacci() !Line {
    var a = try Big.initSet(allocator, 0);
    defer a.deinit();
    var b = try Big.initSet(allocator, 1);
    defer b.deinit();
    for (0..100_000) |_| { // (a, b) = (b, a + b)
        try a.add(&a, &b);
        a.swap(&b);
    }
    const t = try a.toString(allocator, 10, .lower);
    defer allocator.free(t);
    return .{ .text = try std.fmt.allocPrint(allocator, "fib(100000): {d} digits, last {s}", .{ t.len, t[t.len - 20 ..] }), .digits = t.len };
}

fn sqrt2() !Line {
    var small = try Big.initSet(allocator, 2);
    defer small.deinit();
    var s = try power10(2000);
    defer s.deinit();
    try s.mul(&s, &small);
    try small.set(14);
    var x = try power10(999);
    defer x.deinit();
    try x.mul(&x, &small);
    try small.set(2);
    var q = try Big.init(allocator);
    defer q.deinit();
    var rem = try Big.init(allocator);
    defer rem.deinit();
    for (0..12) |_| { // x = (x + s / x) / 2
        try q.divTrunc(&rem, &s, &x);
        try x.add(&x, &q);
        try x.divTrunc(&rem, &x, &small);
    }
    const t = try x.toString(allocator, 10, .lower);
    defer allocator.free(t);
    return decimals("sqrt(2)", t);
}

fn euler() !Line {
    var term = try power10(1010);
    defer term.deinit();
    var e = try term.clone();
    defer e.deinit();
    var k = try Big.init(allocator);
    defer k.deinit();
    var rem = try Big.init(allocator);
    defer rem.deinit();
    for (1..460) |i| { // term = term / k ; e = e + term
        try k.set(i);
        try term.divTrunc(&rem, &term, &k);
        try e.add(&e, &term);
    }
    var scale = try power10(10);
    defer scale.deinit();
    try e.divTrunc(&rem, &e, &scale);
    const t = try e.toString(allocator, 10, .lower);
    defer allocator.free(t);
    return decimals("e", t);
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const r = if (args.len > 1) std.fmt.parseInt(usize, args[1], 10) catch 1 else 1;
    var last: [4]Line = @splat(.{ .text = &.{}, .digits = 0 });
    var digits: usize = 0;
    for (0..r) |_| {
        for (last) |l| allocator.free(l.text);
        last = .{ try factorial(), try fibonacci(), try sqrt2(), try euler() };
        for (last) |l| digits += l.digits;
    }
    var buffer: [4096]u8 = undefined;
    var writer = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const out = &writer.interface;
    for (last) |l| try out.print("{s}\n", .{l.text});
    try out.print("digits: {d}\n", .{digits});
    try out.flush();
}
