// pidigits, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// the spigot of Gibbons (num, acc, den), one term per step and one digit test with two
// divisions, with the multiprecision integers of the standard library (std.math.big.int.Managed).

const std = @import("std");
const Big = std.math.big.int.Managed;

pub fn main(init: std.process.Init) !void {
    const allocator = std.heap.c_allocator;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: usize = if (args.len > 1) try std.fmt.parseInt(usize, args[1], 10) else 27;
    var buffer: [1 << 16]u8 = undefined;
    var writer = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const out = &writer.interface;

    var num = try Big.initSet(allocator, 1);
    var acc = try Big.initSet(allocator, 0);
    var den = try Big.initSet(allocator, 1);
    var d3 = try Big.init(allocator);
    var d4 = try Big.init(allocator);
    var t = try Big.init(allocator);
    var rem = try Big.init(allocator);
    var small = try Big.init(allocator);
    var line: [10]u8 = undefined;
    var i: usize = 0;
    var k: u64 = 0;
    while (i < n) {
        k += 1;
        const k2 = 2 * k + 1;
        try small.set(2);
        try t.mul(&num, &small); // acc = (acc + 2 num) * k2
        try acc.add(&acc, &t);
        try small.set(k2);
        try acc.mul(&acc, &small);
        try den.mul(&den, &small); // den = den * k2
        try small.set(k);
        try num.mul(&num, &small); // num = num * k
        if (num.order(acc) == .gt) continue;
        try small.set(3);
        try t.mul(&num, &small); // d3 = (3 num + acc) / den
        try t.add(&t, &acc);
        try d3.divTrunc(&rem, &t, &den);
        try small.set(4);
        try t.mul(&num, &small); // d4 = (4 num + acc) / den
        try t.add(&t, &acc);
        try d4.divTrunc(&rem, &t, &den);
        if (d3.order(d4) != .eq) continue;
        const digit = try d3.toInt(u8);
        line[i % 10] = '0' + digit;
        i += 1;
        if (i % 10 == 0) try out.print("{s}\t:{d}\n", .{ line, i });
        try small.set(digit);
        try t.mul(&den, &small); // acc = (acc - digit den) * 10
        try acc.sub(&acc, &t);
        try small.set(10);
        try acc.mul(&acc, &small);
        try num.mul(&num, &small); // num = num * 10
    }
    if (i % 10 != 0) {
        @memset(line[i % 10 ..], ' ');
        try out.print("{s}\t:{d}\n", .{ line, i });
    }
    try out.flush();
}
