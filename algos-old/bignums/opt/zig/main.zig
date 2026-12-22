// bignums, optimized table (see SPEC.md, section 5.4): the single-thread algorithm, with the 4r
// computations (four per round, every round independent) taken one by one from an atomic counter by
// BENCH_CPU std.Threads; the lines of the last round are printed. As in the single-thread table
// (see single/README.md): 6000!, fib(100000), sqrt(2) and e to 1000 decimals on multiprecision
// integers (Newton and a fixed-point series), each converted to decimal text, the whole repeated r
// times, with the multiprecision arithmetic written here: magnitudes in 32-bit limbs (base 2^32,
// least significant first) in a growable array, 64-bit intermediate products, schoolbook
// operations, Knuth's algorithm D for the long division, decimal text by repeated division by 10^9.

const std = @import("std");
const allocator = std.heap.c_allocator;

/// A natural number: buf[0..n] least significant limb first, buf[n-1] != 0, n = 0 for zero.
const Big = struct {
    buf: []u32 = &.{},
    n: usize = 0,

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

/// Decimal text of x, by repeated division of a copy by 10^9.
fn text(x: *const Big) []u8 {
    var t = Big{};
    defer t.deinit();
    t.set(x);
    const chunks = allocator.alloc(u32, x.n * 10 / 9 + 2) catch @panic("out of memory");
    defer allocator.free(chunks);
    var k: usize = 0;
    while (t.n > 0) : (k += 1) chunks[k] = t.divSmall(1000000000);
    if (k == 0) return allocator.dupe(u8, "0") catch @panic("out of memory");
    const s = allocator.alloc(u8, 9 * k) catch @panic("out of memory");
    k -= 1;
    var len = (std.fmt.bufPrint(s, "{d}", .{chunks[k]}) catch unreachable).len;
    while (k > 0) {
        k -= 1;
        len += (std.fmt.bufPrint(s[len..], "{d:0>9}", .{chunks[k]}) catch unreachable).len;
    }
    return allocator.realloc(s, len) catch @panic("out of memory");
}

fn power10(e: u32) Big {
    var x = Big.small(1);
    for (0..e) |_| x.mulSmall(&x, 10);
    return x;
}

fn decimals(name: []const u8, t: []const u8) ![]u8 {
    return std.fmt.allocPrint(allocator, "{s}: {s}.{s} ... {s}", .{ name, t[0..1], t[1..11], t[t.len - 20 ..] });
}

fn factorial() ![]u8 {
    var f = Big.small(1);
    defer f.deinit();
    for (2..6001) |k| f.mulSmall(&f, @intCast(k));
    const t = text(&f);
    defer allocator.free(t);
    var sum: u64 = 0;
    for (t) |c| sum += c - '0';
    return std.fmt.allocPrint(allocator, "6000!: {d} digits, sum {d}", .{ t.len, sum });
}

fn fibonacci() ![]u8 {
    var a = Big.small(0);
    var b = Big.small(1);
    for (0..100000) |_| { // (a, b) = (b, a + b)
        a.add(&b);
        std.mem.swap(Big, &a, &b);
    }
    defer a.deinit();
    defer b.deinit();
    const t = text(&a);
    defer allocator.free(t);
    return std.fmt.allocPrint(allocator, "fib(100000): {d} digits, last {s}", .{ t.len, t[t.len - 20 ..] });
}

fn sqrt2() ![]u8 {
    var s = power10(2000); // s = 2 * 10^2000
    defer s.deinit();
    s.mulSmall(&s, 2);
    var x = power10(999); // x = 14 * 10^999 (1.4)
    defer x.deinit();
    x.mulSmall(&x, 14);
    var q = Big{};
    defer q.deinit();
    for (0..12) |_| { // x = (x + s / x) / 2
        q.divide(&s, &x);
        x.add(&q);
        _ = x.divSmall(2);
    }
    const t = text(&x);
    defer allocator.free(t);
    return decimals("sqrt(2)", t);
}

fn euler() ![]u8 {
    var one = power10(1010); // fixed point: 1010 decimals
    defer one.deinit();
    var term = Big{};
    defer term.deinit();
    term.set(&one);
    var e = Big{};
    defer e.deinit();
    e.set(&one);
    for (1..460) |k| { // term = term / k ; e = e + term
        _ = term.divSmall(@intCast(k));
        e.add(&term);
    }
    var scale = power10(10); // keep 1000 decimals
    defer scale.deinit();
    e.divide(&e, &scale);
    const t = text(&e);
    defer allocator.free(t);
    return decimals("e", t);
}

fn worker(tasks: usize, next: *std.atomic.Value(usize), lines: [][]u8) void {
    while (true) {
        const j = next.fetchAdd(1, .monotonic);
        if (j >= tasks) return;
        lines[j] = (switch (j % 4) {
            0 => factorial(),
            1 => fibonacci(),
            2 => sqrt2(),
            else => euler(),
        }) catch @panic("out of memory");
    }
}

/// BENCH_CPU (benchmark harness) when it holds a positive number, else the processors available.
fn benchCpu() !usize {
    if (std.c.getenv("BENCH_CPU")) |p| {
        const n = std.fmt.parseInt(usize, std.mem.span(p), 10) catch 0;
        if (n > 0) return n;
    }
    return std.Thread.getCpuCount();
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const r: usize = @max(1, if (args.len > 1) try std.fmt.parseInt(usize, args[1], 10) else 1);
    const tasks = 4 * r;
    const lines = try allocator.alloc([]u8, tasks);
    defer allocator.free(lines);
    const running = try allocator.alloc(std.Thread, try benchCpu());
    defer allocator.free(running);
    var next = std.atomic.Value(usize).init(0);
    for (running) |*t| t.* = try std.Thread.spawn(.{}, worker, .{ tasks, &next, lines });
    for (running) |t| t.join();
    var buffer: [4096]u8 = undefined;
    var writer = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const out = &writer.interface;
    for (lines[tasks - 4 ..]) |l| try out.print("{s}\n", .{l});
    try out.flush();
    for (lines) |l| allocator.free(l);
}
