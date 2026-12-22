// pidigits, optimized table (see SPEC.md, section 5.4): the program of the single-thread table, since no
// feature of the optimized table applies to this sequential computation; as there (see
// single/README.md): the spigot of Gibbons (num, acc, den), one term per step and one digit test
// with two divisions, with the multiprecision arithmetic written here: magnitudes in 32-bit limbs
// (base 2^32, least significant first) in a growable array plus a sign for acc, 64-bit
// intermediate products, schoolbook operations, Knuth's algorithm D for the long division.

const std = @import("std");
const allocator = std.heap.c_allocator;

/// A natural number: buf[0..n] least significant limb first, buf[n-1] != 0, n = 0 for zero.
const Big = struct {
    buf: []u32 = &.{},
    n: usize = 0,
    neg: bool = false, // sign, used by acc only

    fn small(v: u32) Big {
        var x = Big{};
        x.reserve(1);
        x.buf[0] = v;
        x.n = 1;
        x.trim();
        return x;
    }

    fn deinit(x: *Big) void {
        allocator.free(x.buf);
    }

    fn limbs(x: *const Big) []u32 {
        return x.buf[0..x.n];
    }

    /// Grows the capacity to at least cap (twofold at least), keeping the limbs.
    fn reserve(x: *Big, cap: usize) void {
        if (cap <= x.buf.len) return;
        x.buf = allocator.realloc(x.buf, @max(cap, 2 * x.buf.len)) catch @panic("out of memory");
    }

    fn trim(x: *Big) void {
        while (x.n > 0 and x.buf[x.n - 1] == 0) x.n -= 1;
    }

    fn set(x: *Big, y: *const Big) void {
        if (x == y) return;
        x.reserve(y.n);
        @memcpy(x.buf[0..y.n], y.limbs());
        x.n = y.n;
    }

    /// x += y
    fn add(x: *Big, y: *const Big) void {
        const m = @max(x.n, y.n);
        x.reserve(m + 1);
        var carry: u64 = 0;
        for (0..m) |i| {
            const s = carry + (if (i < x.n) @as(u64, x.buf[i]) else 0) + (if (i < y.n) @as(u64, y.buf[i]) else 0);
            x.buf[i] = @truncate(s);
            carry = s >> 32;
        }
        x.buf[m] = @truncate(carry);
        x.n = m + 1;
        x.trim();
    }

    /// x -= y, x >= y
    fn sub(x: *Big, y: *const Big) void {
        var borrow: u64 = 0;
        for (0..x.n) |i| {
            const t = @as(u64, x.buf[i]) -% (if (i < y.n) @as(u64, y.buf[i]) else 0) -% borrow;
            x.buf[i] = @truncate(t);
            borrow = t >> 63;
        }
        x.trim();
    }

    /// x = y - x, y >= x
    fn rsub(x: *Big, y: *const Big) void {
        x.reserve(y.n);
        var borrow: u64 = 0;
        for (0..y.n) |i| {
            const t = @as(u64, y.buf[i]) -% (if (i < x.n) @as(u64, x.buf[i]) else 0) -% borrow;
            x.buf[i] = @truncate(t);
            borrow = t >> 63;
        }
        x.n = y.n;
        x.trim();
    }

    /// (x, x.neg) += (y, yneg): signed addition of magnitude and sign
    fn addSigned(x: *Big, y: *const Big, yneg: bool) void {
        if (x.neg == yneg) {
            x.add(y);
        } else if (cmp(x, y) >= 0) {
            x.sub(y);
        } else {
            x.rsub(y);
            x.neg = yneg;
        }
        if (x.n == 0) x.neg = false;
    }
    /// x = a * m (x may be a)
    fn mulSmall(x: *Big, a: *const Big, m: u32) void {
        const an = a.n;
        x.reserve(an + 1);
        var carry: u64 = 0;
        for (0..an) |i| {
            const p = @as(u64, a.buf[i]) * m + carry;
            x.buf[i] = @truncate(p);
            carry = p >> 32;
        }
        x.buf[an] = @truncate(carry);
        x.n = an + 1;
        x.trim();
    }

    /// x = x / m, returns x % m
    fn divSmall(x: *Big, m: u32) u32 {
        var rem: u64 = 0;
        var i = x.n;
        while (i > 0) {
            i -= 1;
            const cur = rem << 32 | x.buf[i];
            x.buf[i] = @intCast(cur / m);
            rem = cur % m;
        }
        x.trim();
        return @intCast(rem);
    }

    /// q = a / b (truncated), Knuth's algorithm D; q may be a, not b.
    fn divide(q: *Big, a: *const Big, b: *const Big) void {
        if (b.n == 1) {
            q.set(a);
            _ = q.divSmall(b.buf[0]);
            return;
        }
        if (cmp(a, b) < 0) {
            q.n = 0;
            return;
        }
        const m = a.n;
        const n = b.n;
        const s: u6 = @clz(b.buf[n - 1]);
        const vn = allocator.alloc(u32, n) catch @panic("out of memory");
        defer allocator.free(vn);
        const un = allocator.alloc(u32, m + 1) catch @panic("out of memory");
        defer allocator.free(un);
        var i: usize = n - 1;
        while (i > 0) : (i -= 1) vn[i] = @truncate(@as(u64, b.buf[i]) << s | @as(u64, b.buf[i - 1]) >> (32 - s));
        vn[0] = @truncate(@as(u64, b.buf[0]) << s);
        un[m] = @truncate(@as(u64, a.buf[m - 1]) >> (32 - s));
        i = m - 1;
        while (i > 0) : (i -= 1) un[i] = @truncate(@as(u64, a.buf[i]) << s | @as(u64, a.buf[i - 1]) >> (32 - s));
        un[0] = @truncate(@as(u64, a.buf[0]) << s);
        q.reserve(m - n + 1);
        const vtop: u64 = vn[n - 1];
        const vnext: u64 = vn[n - 2];
        var j: usize = m - n + 1;
        while (j > 0) {
            j -= 1;
            const num = @as(u64, un[j + n]) << 32 | un[j + n - 1];
            var qhat = num / vtop;
            var rhat = num % vtop;
            while (qhat >> 32 != 0 or qhat * vnext > (rhat << 32 | un[j + n - 2])) {
                qhat -= 1;
                rhat += vtop;
                if (rhat >> 32 != 0) break;
            }
            var carry: u64 = 0;
            var borrow: u64 = 0;
            for (0..n) |k| {
                const p = qhat * vn[k] + carry;
                carry = p >> 32;
                const t = @as(u64, un[k + j]) -% (p & 0xFFFFFFFF) -% borrow;
                un[k + j] = @truncate(t);
                borrow = t >> 63;
            }
            const t = @as(u64, un[j + n]) -% carry -% borrow;
            un[j + n] = @truncate(t);
            if (t >> 63 != 0) { // qhat was one too large: add the divisor back
                qhat -= 1;
                carry = 0;
                for (0..n) |k| {
                    const u = @as(u64, un[k + j]) + vn[k] + carry;
                    un[k + j] = @truncate(u);
                    carry = u >> 32;
                }
                un[j + n] +%= @truncate(carry);
            }
            q.buf[j] = @intCast(qhat);
        }
        q.n = m - n + 1;
        q.trim();
    }
};

fn cmp(a: *const Big, b: *const Big) i32 {
    if (a.n != b.n) return if (a.n < b.n) -1 else 1;
    var i = a.n;
    while (i > 0) {
        i -= 1;
        if (a.buf[i] != b.buf[i]) return if (a.buf[i] < b.buf[i]) -1 else 1;
    }
    return 0;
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
    var d3 = Big{};
    var d4 = Big{};
    var t = Big{};
    var line: [10]u8 = undefined;
    var i: usize = 0;
    var k: u32 = 0;
    while (i < n) {
        k += 1;
        const k2 = 2 * k + 1;
        t.mulSmall(&num, 2); // acc = (acc + 2 num) * k2
        acc.addSigned(&t, false);
        acc.mulSmall(&acc, k2);
        den.mulSmall(&den, k2); // den = den * k2
        num.mulSmall(&num, k); // num = num * k
        if (acc.neg or cmp(&num, &acc) > 0) continue;
        d3.mulSmall(&num, 3); // d3 = (3 num + acc) / den
        d3.add(&acc);
        d3.divide(&d3, &den);
        d4.mulSmall(&num, 4); // d4 = (4 num + acc) / den
        d4.add(&acc);
        d4.divide(&d4, &den);
        if (cmp(&d3, &d4) != 0) continue;
        const digit: u32 = if (d3.n > 0) d3.buf[0] else 0;
        line[i % 10] = '0' + @as(u8, @intCast(digit));
        i += 1;
        if (i % 10 == 0) try out.print("{s}\t:{d}\n", .{ line, i });
        t.mulSmall(&den, digit); // acc = (acc - digit den) * 10
        acc.addSigned(&t, true);
        acc.mulSmall(&acc, 10);
        num.mulSmall(&num, 10); // num = num * 10
    }
    if (i % 10 != 0) {
        @memset(line[i % 10 ..], ' ');
        try out.print("{s}\t:{d}\n", .{ line, i });
    }
    try out.flush();
}
