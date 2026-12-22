// pidigits, opt (SPEC.md, §5.4 and annex A.10): a copy of the single program. The spigot is
// sequential, each term needing the previous one, and no family of §5.4 is expected to win 3 % on
// it: see JOURNAL.md, opt table. The single's description follows.
//
// pidigits, single (SPEC.md, annex A.10): Gibbons' spigot on multiprecision integers. For each term
// k: acc = (acc + 2 * num) * (2k + 1), den = den * (2k + 1), num = num * k; when num <= acc, two
// long divisions d3 = (3 * num + acc) / den and d4 = (4 * num + acc) / den; when they agree, d3 is
// the next digit, printed (10 a line, then a tab and the count) and taken out:
// acc = (acc - d3 * den) * 10, num = num * 10.
// The arithmetic is written here: magnitudes in 32-bit limbs in base 2^32, least significant first,
// no leading zero limb, in an array that at least doubles when it runs out of room, plus a sign
// that only acc uses; the six numbers acc, num, den, t, d3 and d4 are created once and every
// operation writes its result into the array of its variable; 64-bit intermediate products and
// carries; one-pass addition and subtraction, multiplication by a one-limb number; Knuth's
// algorithm D for the long division, whose normalized copies are the only arrays allocated in the
// loop.

const std = @import("std");
const Order = std.math.Order;
const allocator = std.heap.c_allocator;

/// An integer: magnitude buf[0..n] least significant limb first, buf[n - 1] != 0, n = 0 for zero,
/// in buf.len allocated limbs; a sign (zero is positive).
const Big = struct {
    buf: []u32 = &.{},
    n: usize = 0,
    neg: bool = false,

    fn small(v: u32) Big {
        var x: Big = .{};
        x.push(v);
        x.trim();
        return x;
    }

    /// Room for len limbs: the array at least doubles.
    fn reserve(x: *Big, len: usize) void {
        if (len <= x.buf.len) return;
        x.buf = allocator.realloc(x.buf, @max(len, 2 * x.buf.len)) catch @panic("out of memory");
    }

    fn trim(x: *Big) void {
        while (x.n > 0 and x.buf[x.n - 1] == 0) x.n -= 1;
    }

    fn push(x: *Big, v: u32) void {
        x.reserve(x.n + 1);
        x.buf[x.n] = v;
        x.n += 1;
    }

    /// |x| = |x| + |y|: one pass, carry propagated.
    fn addAbs(x: *Big, y: *const Big) void {
        if (x.n < y.n) {
            x.reserve(y.n);
            @memset(x.buf[x.n..y.n], 0);
            x.n = y.n;
        }
        var carry: u64 = 0;
        for (x.buf[0..y.n], y.buf[0..y.n]) |*r, v| {
            const s = @as(u64, r.*) + v + carry;
            r.* = @truncate(s);
            carry = s >> 32;
        }
        for (x.buf[y.n..x.n]) |*r| {
            const s = @as(u64, r.*) + carry;
            r.* = @truncate(s);
            carry = s >> 32;
        }
        if (carry != 0) x.push(@truncate(carry));
    }

    /// |x| = |x| - |y|, |x| >= |y|: one pass, borrow propagated.
    fn subAbs(x: *Big, y: *const Big) void {
        var borrow: u64 = 0;
        for (x.buf[0..y.n], y.buf[0..y.n]) |*r, v| {
            const t = @as(u64, r.*) -% v -% borrow;
            r.* = @truncate(t);
            borrow = t >> 63;
        }
        for (x.buf[y.n..x.n]) |*r| {
            const t = @as(u64, r.*) -% borrow;
            r.* = @truncate(t);
            borrow = t >> 63;
        }
        x.trim();
    }

    /// |x| = |y| - |x|, |y| >= |x|: one pass, borrow propagated.
    fn rsubAbs(x: *Big, y: *const Big) void {
        x.reserve(y.n);
        @memset(x.buf[x.n..y.n], 0);
        x.n = y.n;
        var borrow: u64 = 0;
        for (x.buf[0..y.n], y.buf[0..y.n]) |*r, v| {
            const t = @as(u64, v) -% r.* -% borrow;
            r.* = @truncate(t);
            borrow = t >> 63;
        }
        x.trim();
    }

    /// x = x + y (yneg false) or x - y (yneg true), y >= 0: equal signs add the magnitudes, else
    /// the smaller magnitude is subtracted from the larger, which gives its sign.
    fn addSigned(x: *Big, y: *const Big, yneg: bool) void {
        if (x.neg == yneg) {
            x.addAbs(y);
        } else if (cmpAbs(x, y) != .lt) {
            x.subAbs(y);
        } else {
            x.rsubAbs(y);
            x.neg = yneg;
        }
        if (x.n == 0) x.neg = false;
    }

    /// x = a * m, a >= 0, x other than a: one pass, 64-bit carry.
    fn mulFrom(x: *Big, a: *const Big, m: u32) void {
        x.reserve(a.n);
        x.n = a.n;
        var carry: u64 = 0;
        for (x.buf[0..a.n], a.buf[0..a.n]) |*r, v| {
            const p = @as(u64, v) * m + carry;
            r.* = @truncate(p);
            carry = p >> 32;
        }
        if (carry != 0) x.push(@truncate(carry));
        x.trim(); // m = 0
    }

    /// x = x * m: one pass, 64-bit carry; the sign stays.
    fn mulSmall(x: *Big, m: u32) void {
        var carry: u64 = 0;
        for (x.buf[0..x.n]) |*r| {
            const p = @as(u64, r.*) * m + carry;
            r.* = @truncate(p);
            carry = p >> 32;
        }
        if (carry != 0) x.push(@truncate(carry));
        x.trim(); // m = 0
    }

    /// x = x / m, x >= 0: one pass from the most significant limb.
    fn divSmall(x: *Big, m: u32) void {
        var rem: u64 = 0;
        var i = x.n;
        while (i > 0) {
            i -= 1;
            const cur = rem << 32 | x.buf[i];
            x.buf[i] = @truncate(cur / m);
            rem = cur % m;
        }
        x.trim();
    }

    /// x = x / b, x >= 0 and b > 0, truncated: 0 if x < b, divSmall if b has one limb, else
    /// Knuth's algorithm D (TAOCP vol. 2, 4.3.1) in base 2^32 on copies of x and b shifted left
    /// until the top bit of b is set, the quotient written into x's array.
    fn div(x: *Big, b: *const Big) void {
        if (cmp(x, b) == .lt) {
            x.n = 0;
            return;
        }
        if (b.n == 1) {
            x.divSmall(b.buf[0]);
            return;
        }
        const m = x.n;
        const n = b.n;
        const s: u5 = @intCast(@clz(b.buf[n - 1])); // b.buf[n - 1] != 0
        // The u64 shift by 32 - s gives 0 where a u32 shift by 32 (s = 0) is not allowed.
        const rs: u6 = 32 - @as(u6, s);
        const vn = allocator.alloc(u32, n) catch @panic("out of memory");
        defer allocator.free(vn);
        var i = n - 1;
        while (i > 0) : (i -= 1) vn[i] = b.buf[i] << s | @as(u32, @truncate(@as(u64, b.buf[i - 1]) >> rs));
        vn[0] = b.buf[0] << s;
        const a = x.buf;
        const un = allocator.alloc(u32, m + 1) catch @panic("out of memory");
        defer allocator.free(un);
        un[m] = @truncate(@as(u64, a[m - 1]) >> rs);
        i = m - 1;
        while (i > 0) : (i -= 1) un[i] = a[i] << s | @as(u32, @truncate(@as(u64, a[i - 1]) >> rs));
        un[0] = a[0] << s;
        x.n = m - n + 1; // every quotient limb is written below
        const vtop: u64 = vn[n - 1];
        const vnext: u64 = vn[n - 2];
        var j = m - n + 1;
        while (j > 0) {
            j -= 1;
            // Estimate from the two top limbs, corrected by the next limb of the divisor.
            const top = @as(u64, un[j + n]) << 32 | un[j + n - 1];
            var qhat = top / vtop;
            var rhat = top % vtop;
            while (qhat >> 32 != 0 or qhat * vnext > (rhat << 32 | un[j + n - 2])) {
                qhat -= 1;
                rhat += vtop;
                if (rhat >> 32 != 0) break;
            }
            // un[j..j+n] -= qhat * vn
            const u = un[j .. j + n + 1];
            var carry: u64 = 0;
            var borrow: u64 = 0;
            for (u[0..n], vn) |*r, v| {
                const p = qhat * v + carry;
                carry = p >> 32;
                const t = @as(u64, r.*) -% @as(u32, @truncate(p)) -% borrow;
                r.* = @truncate(t);
                borrow = t >> 63;
            }
            const t = @as(u64, u[n]) -% carry -% borrow;
            u[n] = @truncate(t);
            if (t >> 63 != 0) {
                // qhat was one too large: add the divisor back.
                qhat -= 1;
                carry = 0;
                for (u[0..n], vn) |*r, v| {
                    const w = @as(u64, r.*) + v + carry;
                    r.* = @truncate(w);
                    carry = w >> 32;
                }
                u[n] +%= @truncate(carry);
            }
            x.buf[j] = @truncate(qhat);
        }
        x.trim();
    }
};

/// Magnitudes: number of limbs, then limbs from the most significant.
fn cmpAbs(a: *const Big, b: *const Big) Order {
    if (a.n != b.n) return std.math.order(a.n, b.n);
    var i = a.n;
    while (i > 0) {
        i -= 1;
        if (a.buf[i] != b.buf[i]) return std.math.order(a.buf[i], b.buf[i]);
    }
    return .eq;
}

/// Sign, then magnitudes.
fn cmp(a: *const Big, b: *const Big) Order {
    if (a.neg != b.neg) return if (a.neg) .lt else .gt;
    return if (a.neg) cmpAbs(b, a) else cmpAbs(a, b);
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: usize = if (args.len > 1) try std.fmt.parseInt(usize, args[1], 10) else 27;
    var buffer: [1 << 16]u8 = undefined;
    var writer = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const out = &writer.interface;

    var num = Big.small(1);
    var acc = Big.small(0);
    var den = Big.small(1);
    var t = Big.small(0);
    var d3 = Big.small(0);
    var d4 = Big.small(0);
    var k: u32 = 0;
    var i: usize = 0;
    while (i < n) {
        k += 1;
        const k2 = 2 * k + 1;
        t.mulFrom(&num, 2); // acc = (acc + 2 * num) * k2
        acc.addSigned(&t, false);
        acc.mulSmall(k2);
        den.mulSmall(k2);
        num.mulSmall(k);
        if (cmp(&num, &acc) == .gt) continue;
        d3.mulFrom(&num, 3); // d3 = (3 * num + acc) / den, acc >= num > 0 here
        d3.addAbs(&acc);
        d3.div(&den);
        d4.mulFrom(&num, 4); // d4 = (4 * num + acc) / den
        d4.addAbs(&acc);
        d4.div(&den);
        if (cmp(&d3, &d4) != .eq) continue;
        const digit: u32 = if (d3.n > 0) d3.buf[0] else 0;
        try out.writeByte('0' + @as(u8, @intCast(digit)));
        i += 1;
        if (i % 10 == 0) try out.print("\t:{d}\n", .{i});
        t.mulFrom(&den, digit); // acc = (acc - d3 * den) * 10
        acc.addSigned(&t, true);
        acc.mulSmall(10);
        num.mulSmall(10);
    }
    if (i % 10 != 0) {
        try out.splatByteAll(' ', 10 - i % 10);
        try out.print("\t:{d}\n", .{i});
    }
    try out.flush();
}
