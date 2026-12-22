// Reference of examples/algos/zstd in Zig: the same corpora and work as ZstdBench.tenor and
// single/c/main.c, with the reference implementation libzstd called through its C interface
// (contexts reused, one frame per corpus with its content size and checksum). Arguments: corpus size
// in MiB (default 8), number of timed runs (default 10). Standard output: corpus checksums and round
// trip checks; standard error: sizes, ratios and best throughputs (MB = 10^6 bytes).

const std = @import("std");

// The part of the libzstd interface used here (zstd.h).
const CCtx = opaque {};
const DCtx = opaque {};

const ZSTD_c_compressionLevel: c_int = 100;
const ZSTD_c_checksumFlag: c_int = 201;

extern fn ZSTD_compressBound(srcSize: usize) usize;
extern fn ZSTD_createCCtx() ?*CCtx;
extern fn ZSTD_freeCCtx(cctx: ?*CCtx) usize;
extern fn ZSTD_CCtx_setParameter(cctx: ?*CCtx, param: c_int, value: c_int) usize;
extern fn ZSTD_compress2(cctx: ?*CCtx, dst: ?*anyopaque, dstCapacity: usize, src: ?*const anyopaque, srcSize: usize) usize;
extern fn ZSTD_createDCtx() ?*DCtx;
extern fn ZSTD_freeDCtx(dctx: ?*DCtx) usize;
extern fn ZSTD_decompressDCtx(dctx: ?*DCtx, dst: ?*anyopaque, dstCapacity: usize, src: ?*const anyopaque, srcSize: usize) usize;
extern fn ZSTD_isError(result: usize) c_uint;
extern fn ZSTD_getErrorName(result: usize) [*:0]const u8;

var stdout_buffer: [4096]u8 = undefined;
var stderr_buffer: [4096]u8 = undefined;

/// High-resolution monotonic time in nanoseconds (the performance counter on Windows).
fn now(io: std.Io) u64 {
    return @intCast(std.Io.Clock.awake.now(io).nanoseconds);
}

var state: u64 = 0x9E3779B97F4A7C15;

fn next() u64 {
    state = state *% 6364136223846793005 +% 1442695040888963407;
    return state >> 33;
}

const words = [_][]const u8{
    "the",     "of",          "and",    "to",      "in",       "a",      "is",       "that",    "for",     "it",
    "as",      "was",         "with",   "be",      "by",       "on",     "not",      "he",      "this",    "are",
    "or",      "his",         "from",   "at",      "which",    "but",    "have",     "an",      "had",     "they",
    "you",     "were",        "their",  "one",     "all",      "we",     "can",      "her",     "has",     "there",
    "been",    "if",          "more",   "when",    "will",     "would",  "who",      "so",      "no",      "compression",
    "stream",  "window",      "literal", "sequence", "offset", "entropy", "table",   "state",   "decoder", "encoder",
    "frame",   "block",       "Huffman", "checksum",
};

fn allocate(size: usize) []u8 {
    const p: [*]u8 = @ptrCast(std.c.malloc(size) orelse @panic("out of memory"));
    return p[0..size];
}

fn allocateZeroed(size: usize) []u8 {
    const p: [*]u8 = @ptrCast(std.c.calloc(size, 1) orelse @panic("out of memory"));
    return p[0..size];
}

fn release(b: []u8) void {
    std.c.free(b.ptr);
}

fn text(size: usize) []u8 {
    const out = allocateZeroed(size);
    var p: usize = 0;
    var column: u64 = 0;
    var left: u64 = 0;
    var capital = true;
    var digits: [12]u8 = undefined;
    while (p < size) {
        if (left == 0) {
            left = 4 + next() % 16;
            capital = true;
        }
        const r = next();
        var w: []const u8 = words[@intCast(((r & 63) * ((r >> 6) & 63)) >> 6)];
        if ((r >> 12) % 16 == 0) {
            var v = (r >> 16) % 100000;
            var n: usize = 0;
            while (true) {
                digits[n] = @intCast(48 + v % 10);
                n += 1;
                v /= 10;
                if (v == 0) break;
            }
            for (0..n / 2) |i| std.mem.swap(u8, &digits[i], &digits[n - 1 - i]);
            w = digits[0..n];
        }
        var i: usize = 0;
        while (i < w.len and p < size) : (i += 1) {
            var c = w[i];
            if (i == 0 and capital and c >= 97) c -= 32;
            out[p] = c;
            p += 1;
        }
        capital = false;
        column += w.len;
        left -= 1;
        if (left == 0 and p < size) {
            out[p] = 46;
            p += 1;
            column += 1;
        }
        if (p < size) {
            if (column >= 72) {
                out[p] = 10;
                column = 0;
            } else {
                out[p] = 32;
                column += 1;
            }
            p += 1;
        }
    }
    return out;
}

const tags = [_][]const u8{
    "alpha", "beta", "gamma",  "delta", "epsilon", "zeta", "eta",     "theta",
    "iota",  "kappa", "lambda", "mu",   "nu",      "xi",   "omicron", "pi",
};

fn put(b: []u8, p: usize, v: u64, n: usize) void {
    for (0..n) |i| b[p + i] = @truncate(v >> @intCast(8 * i));
}

fn binary(size: usize) []u8 {
    const out = allocateZeroed(size);
    var time: u64 = 1700000000;
    var value: u64 = 1 << 31;
    const records = size / 32;
    for (0..records) |i| {
        const p = i * 32;
        const r = next();
        time +%= r % 1000;
        value = value +% (r >> 10) % 201 -% 100;
        put(out, p, i, 4);
        put(out, p + 4, time, 4);
        put(out, p + 8, value, 4);
        put(out, p + 12, ((r >> 18) % 8) * 257, 2);
        put(out, p + 14, @as(u64, 1) << @intCast((r >> 21) % 4), 2);
        const tag = tags[@intCast((r >> 23) % 16)];
        for (tag[0..@min(tag.len, 8)], 0..) |c, k| out[p + 16 + k] = c;
        if ((r >> 27) % 2 == 0) {
            put(out, p + 24, next(), 4);
            put(out, p + 28, next(), 4);
        }
    }
    return out;
}

fn fnv(b: []const u8) u64 {
    var h: u64 = 0xCBF29CE484222325;
    for (b) |c| h = (h ^ c) *% 0x100000001B3;
    return h;
}

fn run(io: std.Io, out: *std.Io.Writer, err: *std.Io.Writer, name: []const u8, data: []const u8, runs: u64) !void {
    const size = data.len;
    try out.print("{s}: {d} bytes, fnv {x:0>16}\n", .{ name, size, fnv(data) });
    const back = allocate(size);
    defer release(back);
    const cap = ZSTD_compressBound(size);
    const z = allocate(cap);
    defer release(z);
    const d = ZSTD_createDCtx();
    defer _ = ZSTD_freeDCtx(d);
    var level: c_int = 1;
    while (level <= 3) : (level += 2) {
        const c = ZSTD_createCCtx();
        defer _ = ZSTD_freeCCtx(c);
        _ = ZSTD_CCtx_setParameter(c, ZSTD_c_compressionLevel, level);
        _ = ZSTD_CCtx_setParameter(c, ZSTD_c_checksumFlag, 1);
        var zn = ZSTD_compress2(c, z.ptr, cap, data.ptr, size);
        var best_c: u64 = std.math.maxInt(u64);
        var best_d: u64 = std.math.maxInt(u64);
        var k: u64 = 0;
        while (k < runs) : (k += 1) {
            const t0 = now(io);
            zn = ZSTD_compress2(c, z.ptr, cap, data.ptr, size);
            const t = now(io) - t0;
            if (t < best_c) best_c = t;
        }
        if (ZSTD_isError(zn) != 0) {
            try out.flush();
            try err.print("{s}\n", .{ZSTD_getErrorName(zn)});
            try err.flush();
            std.process.exit(1);
        }
        var n = ZSTD_decompressDCtx(d, back.ptr, size, z.ptr, zn);
        k = 0;
        while (k < runs) : (k += 1) {
            const t0 = now(io);
            n = ZSTD_decompressDCtx(d, back.ptr, size, z.ptr, zn);
            const t = now(io) - t0;
            if (t < best_d) best_d = t;
        }
        const ok = n == size and std.mem.eql(u8, back, data);
        try out.print("  level {d}: round trip {s}\n", .{ level, if (ok) "ok" else "FAILED" });
        try out.flush();
        const bytes: f64 = @floatFromInt(size);
        try err.print("zig {s} level {d}: {d} -> {d} bytes, ratio {d:.3}, compress {d:.1} MB/s, decompress {d:.1} MB/s\n", .{
            name,
            level,
            size,
            zn,
            bytes / @as(f64, @floatFromInt(zn)),
            bytes * 1000.0 / @as(f64, @floatFromInt(best_c)),
            bytes * 1000.0 / @as(f64, @floatFromInt(best_d)),
        });
        try err.flush();
    }
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const mib: u64 = if (args.len > 1) try std.fmt.parseInt(u64, args[1], 10) else 8;
    const runs: u64 = if (args.len > 2) try std.fmt.parseInt(u64, args[2], 10) else 10;
    const size: usize = @intCast(mib * 1048576);

    var stdout_writer = std.Io.File.stdout().writerStreaming(init.io, &stdout_buffer);
    var stderr_writer = std.Io.File.stderr().writerStreaming(init.io, &stderr_buffer);
    const out = &stdout_writer.interface;
    const err = &stderr_writer.interface;

    const t = text(size);
    defer release(t);
    try run(init.io, out, err, "text", t, runs);
    const b = binary(size);
    defer release(b);
    try run(init.io, out, err, "binary", b, runs);
    try out.flush();
}
