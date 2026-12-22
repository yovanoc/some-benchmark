// pidigits, eco-single (SPEC.md, annex A.10): Gibbons' spigot on the multiprecision integers of the
// standard library, std.math.big.int.Managed, which has no multiplication by a machine integer:
// each small factor is set into a Managed and multiplied as one. For each term k:
// acc = (acc + 2 * num) * (2k + 1), den = den * (2k + 1), num = num * k; when num <= acc,
// d3 = (3 * num + acc) / den and d4 = (4 * num + acc) / den; when they agree, d3 is the next digit,
// printed (10 a line, then a tab and the count) and taken out: acc = (acc - d3 * den) * 10,
// num = num * 10.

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
    var t = try Big.init(allocator);
    var d3 = try Big.init(allocator);
    var d4 = try Big.init(allocator);
    var rem = try Big.init(allocator);
    var m = try Big.init(allocator); // the small factor
    var k: u32 = 0;
    var i: usize = 0;
    while (i < n) {
        k += 1;
        const k2 = 2 * k + 1;
        try m.set(2);
        try t.mul(&num, &m); // acc = (acc + 2 * num) * k2
        try acc.add(&acc, &t);
        try m.set(k2);
        try acc.mul(&acc, &m);
        try den.mul(&den, &m);
        try m.set(k);
        try num.mul(&num, &m);
        if (num.order(acc) == .gt) continue;
        try m.set(3);
        try t.mul(&num, &m); // d3 = (3 * num + acc) / den, truncated
        try t.add(&t, &acc);
        try d3.divTrunc(&rem, &t, &den);
        try m.set(4);
        try t.mul(&num, &m); // d4 = (4 * num + acc) / den
        try t.add(&t, &acc);
        try d4.divTrunc(&rem, &t, &den);
        if (d3.order(d4) != .eq) continue;
        try out.writeByte('0' + try d3.toInt(u8));
        i += 1;
        if (i % 10 == 0) try out.print("\t:{d}\n", .{i});
        try t.mul(&den, &d3); // acc = (acc - d3 * den) * 10
        try acc.sub(&acc, &t);
        try m.set(10);
        try acc.mul(&acc, &m);
        try num.mul(&num, &m);
    }
    if (i % 10 != 0) {
        try out.splatByteAll(' ', 10 - i % 10);
        try out.print("\t:{d}\n", .{i});
    }
    try out.flush();
}
