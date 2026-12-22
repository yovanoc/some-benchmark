// bignums, opt (SPEC.md, §5.4 and annex A.1): the single program, plus family 1 (standard threads,
// free split). The rounds run one after the other; inside a round, its four independent
// computations are taken one by one, longest first, from an atomic counter by min(BENCH_CPU, 4)
// threads (std.Thread, the main thread included), each with its own integers.
// The computations, on multiprecision naturals, each converted to decimal text: 6000! (f = f * k for
// k = 2..6000), fib(100000) (a = a + b, then a and b swapped), sqrt(2) to 1000 decimals
// (s = 2 * 10^2000, x = 14 * 10^999, twelve Newton steps x = (x + s / x) / 2) and e to 1000
// decimals (term = 10^1010, e = term, then term = term / k and e = e + term for k = 1..459, and
// e = e / 10^10). The four run r times; the lines of the last round are printed, then the total
// length of the 4r decimal texts.
// The arithmetic is written here: 32-bit limbs in base 2^32, least significant first, no leading
// zero limb, in a std.ArrayList grown to twice its capacity at least; 64-bit intermediate products
// and carries; one-pass addition, and multiplication and division by a one-limb number; Knuth's
// algorithm D for the long division; decimal text by repeated division of a copy by 10^9.

const std = @import("std");
const allocator = std.heap.c_allocator;

fn oom() noreturn {
    @panic("out of memory");
}

/// A natural number: limbs least significant first, no leading zero limb, empty for zero.
const Big = struct {
    d: std.ArrayList(u32) = .empty,

    fn small(v: u32) Big {
        var x: Big = .{};
        x.reserve(1);
        x.d.appendAssumeCapacity(v);
        x.trim();
        return x;
    }

    fn clone(x: *const Big) Big {
        var y: Big = .{};
        y.reserve(x.d.items.len);
        y.d.appendSliceAssumeCapacity(x.d.items);
        return y;
    }

    fn deinit(x: *Big) void {
        x.d.deinit(allocator);
    }

    /// Room for n limbs: the array grows to twice its capacity at least (ArrayList alone grows by
    /// half).
    fn reserve(x: *Big, n: usize) void {
        if (n > x.d.capacity) x.d.ensureTotalCapacityPrecise(allocator, @max(n, 2 * x.d.capacity)) catch oom();
    }

    fn trim(x: *Big) void {
        while (x.d.items.len > 0 and x.d.items[x.d.items.len - 1] == 0) x.d.items.len -= 1;
    }

    /// x = x + y: one pass, carry propagated.
    fn add(x: *Big, y: *const Big) void {
        const n = y.d.items.len;
        if (x.d.items.len < n) {
            x.reserve(n);
            x.d.appendNTimesAssumeCapacity(0, n - x.d.items.len);
        }
        const d = x.d.items;
        var carry: u64 = 0;
        for (d[0..n], y.d.items) |*a, b| {
            const s = @as(u64, a.*) + b + carry;
            a.* = @truncate(s);
            carry = s >> 32;
        }
        for (d[n..]) |*a| {
            const s = @as(u64, a.*) + carry;
            a.* = @truncate(s);
            carry = s >> 32;
        }
        if (carry != 0) {
            x.reserve(d.len + 1);
            x.d.appendAssumeCapacity(@intCast(carry));
        }
    }

    /// x = x * m: one pass, 64-bit carry.
    fn mulSmall(x: *Big, m: u32) void {
        var carry: u64 = 0;
        for (x.d.items) |*a| {
            const p = @as(u64, a.*) * m + carry;
            a.* = @truncate(p);
            carry = p >> 32;
        }
        if (carry != 0) {
            x.reserve(x.d.items.len + 1);
            x.d.appendAssumeCapacity(@intCast(carry));
        }
        x.trim(); // m = 0
    }

    /// x = x / m, returns x % m: one pass from the most significant limb.
    fn divSmall(x: *Big, m: u32) u32 {
        var rem: u64 = 0;
        var i = x.d.items.len;
        while (i > 0) {
            i -= 1;
            const cur = rem << 32 | x.d.items[i];
            x.d.items[i] = @intCast(cur / m);
            rem = cur % m;
        }
        x.trim();
        return @intCast(rem);
    }
};

/// Number of limbs, then limbs from the most significant.
fn cmp(a: *const Big, b: *const Big) std.math.Order {
    const x = a.d.items;
    const y = b.d.items;
    if (x.len != y.len) return std.math.order(x.len, y.len);
    var i = x.len;
    while (i > 0) {
        i -= 1;
        if (x[i] != y[i]) return std.math.order(x[i], y[i]);
    }
    return .eq;
}

/// a / b, truncated: Knuth's algorithm D (TAOCP vol. 2, 4.3.1) in base 2^32, on copies of a and b
/// shifted left until the top bit of b is set; a one-limb divisor goes through divSmall.
fn divide(a: *const Big, b: *const Big) Big {
    const u = a.d.items;
    const v = b.d.items;
    if (v.len == 1) {
        var q = a.clone();
        _ = q.divSmall(v[0]);
        return q;
    }
    if (cmp(a, b) == .lt) return .{};
    const m = u.len;
    const n = v.len;
    const s: u5 = @intCast(@clz(v[n - 1]));
    // The 64-bit shift by 32 - s gives 0 where a 32-bit shift by 32 (s = 0) would not compile.
    const r: u6 = 32 - @as(u6, s);
    const vn = allocator.alloc(u32, n) catch oom();
    defer allocator.free(vn);
    var i = n - 1;
    while (i > 0) : (i -= 1) vn[i] = v[i] << s | @as(u32, @intCast(@as(u64, v[i - 1]) >> r));
    vn[0] = v[0] << s;
    const un = allocator.alloc(u32, m + 1) catch oom();
    defer allocator.free(un);
    un[m] = @intCast(@as(u64, u[m - 1]) >> r);
    i = m - 1;
    while (i > 0) : (i -= 1) un[i] = u[i] << s | @as(u32, @intCast(@as(u64, u[i - 1]) >> r));
    un[0] = u[0] << s;
    var q: Big = .{};
    q.reserve(m - n + 1);
    const qd = q.d.addManyAsSliceAssumeCapacity(m - n + 1);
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
        const w = un[j .. j + n + 1];
        var carry: u64 = 0;
        var borrow: u64 = 0;
        for (w[0..n], vn) |*x, y| {
            const p = qhat * y + carry;
            carry = p >> 32;
            const t = @as(u64, x.*) -% (p & 0xffff_ffff) -% borrow;
            x.* = @truncate(t);
            borrow = t >> 63;
        }
        const t = @as(u64, w[n]) -% carry -% borrow;
        w[n] = @truncate(t);
        if (t >> 63 != 0) {
            // qhat was one too large: add the divisor back.
            qhat -= 1;
            carry = 0;
            for (w[0..n], vn) |*x, y| {
                const sum = @as(u64, x.*) + y + carry;
                x.* = @truncate(sum);
                carry = sum >> 32;
            }
            w[n] +%= @truncate(carry);
        }
        qd[j] = @intCast(qhat);
    }
    q.trim();
    return q;
}

/// Decimal text: repeated division of a copy by 10^9, the chunks written from the last one, on 9
/// digits padded with zeros except the first.
fn text(x: *const Big) std.ArrayList(u8) {
    var t = x.clone();
    defer t.deinit();
    // 9.64 digits per limb: at most n * 10 / 9 + 2 chunks of 9 digits.
    var chunks = std.ArrayList(u32).initCapacity(allocator, x.d.items.len * 10 / 9 + 2) catch oom();
    defer chunks.deinit(allocator);
    while (t.d.items.len > 0) chunks.appendAssumeCapacity(t.divSmall(1_000_000_000));
    var s = std.ArrayList(u8).initCapacity(allocator, 9 * chunks.items.len + 1) catch oom();
    s.printAssumeCapacity("{d}", .{chunks.pop() orelse 0});
    while (chunks.pop()) |c| s.printAssumeCapacity("{d:0>9}", .{c});
    return s;
}

/// 10^n: 1 multiplied n times by 10.
fn power10(n: usize) Big {
    var x = Big.small(1);
    for (0..n) |_| x.mulSmall(10);
    return x;
}

/// The line of a computation and the length of its decimal text.
const Line = struct { text: []u8, digits: usize };

fn line(digits: usize, comptime fmt: []const u8, args: anytype) Line {
    return .{ .text = std.fmt.allocPrint(allocator, fmt, args) catch oom(), .digits = digits };
}

fn decimals(name: []const u8, t: []const u8) Line {
    return line(t.len, "{s}: {s}.{s} ... {s}", .{ name, t[0..1], t[1..11], t[t.len - 20 ..] });
}

fn factorial() Line {
    var f = Big.small(1);
    defer f.deinit();
    for (2..6001) |k| f.mulSmall(@intCast(k));
    var t = text(&f);
    defer t.deinit(allocator);
    var sum: usize = 0;
    for (t.items) |c| sum += c - '0';
    return line(t.items.len, "6000!: {d} digits, sum {d}", .{ t.items.len, sum });
}

fn fibonacci() Line {
    var a = Big.small(0);
    defer a.deinit();
    var b = Big.small(1);
    defer b.deinit();
    for (0..100_000) |_| {
        a.add(&b);
        std.mem.swap(Big, &a, &b); // the two arrays, without copying them
    }
    var t = text(&a);
    defer t.deinit(allocator);
    const s = t.items;
    return line(s.len, "fib(100000): {d} digits, last {s}", .{ s.len, s[s.len - 20 ..] });
}

fn sqrt2() Line {
    var s = power10(2000);
    defer s.deinit();
    s.mulSmall(2);
    var x = power10(999);
    defer x.deinit();
    x.mulSmall(14);
    for (0..12) |_| {
        var q = divide(&s, &x);
        defer q.deinit();
        x.add(&q);
        _ = x.divSmall(2);
    }
    var t = text(&x);
    defer t.deinit(allocator);
    return decimals("sqrt(2)", t.items);
}

fn euler() Line {
    var term = power10(1010);
    defer term.deinit();
    var e = term.clone();
    defer e.deinit();
    for (1..460) |k| {
        _ = term.divSmall(@intCast(k));
        e.add(&term);
    }
    var scale = power10(10);
    defer scale.deinit();
    var q = divide(&e, &scale);
    defer q.deinit();
    var t = text(&q);
    defer t.deinit(allocator);
    return decimals("e", t.items);
}

/// The four computations of a round, longest first, each with the index of its line.
const tasks = [_]struct { usize, *const fn () Line }{
    .{ 1, &fibonacci }, .{ 0, &factorial }, .{ 2, &sqrt2 }, .{ 3, &euler },
};

/// Takes the computations of the round one by one from the counter until none is left.
fn work(next: *std.atomic.Value(usize), lines: *[tasks.len]Line) void {
    while (true) {
        const i = next.fetchAdd(1, .monotonic);
        if (i >= tasks.len) return;
        const index, const run = tasks[i];
        lines[index] = run();
    }
}

/// BENCH_CPU when it holds a positive number, else the processors available.
fn threads(environ: *const std.process.Environ.Map) usize {
    if (environ.get("BENCH_CPU")) |v| {
        const n = std.fmt.parseInt(usize, v, 10) catch 0;
        if (n > 0) return n;
    }
    return std.Thread.getCpuCount() catch 1;
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const r = if (args.len > 1) std.fmt.parseInt(usize, args[1], 10) catch 1 else 1;
    var helpers: [tasks.len - 1]std.Thread = undefined;
    const spawned = helpers[0 .. @min(threads(init.environ_map), tasks.len) - 1];
    var last: [tasks.len]Line = @splat(.{ .text = &.{}, .digits = 0 });
    var digits: usize = 0;
    for (0..r) |_| {
        for (last) |l| allocator.free(l.text);
        var next: std.atomic.Value(usize) = .init(0);
        for (spawned) |*t| t.* = try std.Thread.spawn(.{}, work, .{ &next, &last });
        work(&next, &last);
        for (spawned) |t| t.join();
        for (last) |l| digits += l.digits;
    }
    var buffer: [4096]u8 = undefined;
    var writer = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const out = &writer.interface;
    for (last) |l| try out.print("{s}\n", .{l.text});
    try out.print("digits: {d}\n", .{digits});
    try out.flush();
}
