// spectral-norm, single table (SPEC.md, annex A.13), one thread: 10 rounds of v = AᵗA·u, u = AᵗA·v,
// with A(i, j) = 1 / ((i+j)(i+j+1)/2 + i + 1), the denominator computed in integers then divided
// for each element (no cached matrix, no approximate reciprocal), and one scalar sum per row in the
// order j = 0 … n-1; then sqrt(u·v / v·v), each dot product a single sum in index order, printed
// with 9 decimals.

const std = @import("std");

fn a(i: usize, j: usize) f64 {
    const d: i64 = @intCast((i + j) * (i + j + 1) / 2 + i + 1); // signed: one cvtsi2sd on x86-64-v1, as C int; usize→f64 takes several
    return 1.0 / @as(f64, @floatFromInt(d));
}

fn av(v: []const f64, out: []f64) void {
    for (out, 0..) |*o, i| {
        var s: f64 = 0.0;
        for (v, 0..) |x, j| s += a(i, j) * x;
        o.* = s;
    }
}

fn atv(v: []const f64, out: []f64) void {
    for (out, 0..) |*o, i| {
        var s: f64 = 0.0;
        for (v, 0..) |x, j| s += a(j, i) * x;
        o.* = s;
    }
}

fn atav(v: []const f64, out: []f64, tmp: []f64) void {
    av(v, tmp);
    atv(tmp, out);
}

pub fn main(init: std.process.Init) !void {
    var args = init.minimal.args.iterate();
    _ = args.skip();
    const n = if (args.next()) |s| try std.fmt.parseInt(usize, s, 10) else 5500;
    const gpa = init.gpa;
    const u = try gpa.alloc(f64, n);
    defer gpa.free(u);
    const v = try gpa.alloc(f64, n);
    defer gpa.free(v);
    const tmp = try gpa.alloc(f64, n);
    defer gpa.free(tmp);
    @memset(u, 1.0);
    @memset(v, 0.0);
    @memset(tmp, 0.0);
    for (0..10) |_| {
        atav(u, v, tmp);
        atav(v, u, tmp);
    }
    var vbv: f64 = 0.0;
    var vv: f64 = 0.0;
    for (u, v) |x, y| {
        vbv += x * y;
        vv += y * y;
    }
    // printf rounds from the exact binary value, ties to even (SPEC.md §4.7); std.fmt's {d:.9} rounds
    // the shortest round-trip digits half up, a double rounding.
    _ = std.c.printf("%.9f\n", @sqrt(vbv / vv));
}
