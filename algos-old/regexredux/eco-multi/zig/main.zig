// regex-redux, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the single-thread algorithm, whose ten tasks (task 0: the five replacements one
// after the other; tasks 1 to 9: the nine variant counts) are split into BENCH_CPU contiguous runs,
// one thread per run, created then joined once; reading and cleaning stay on the main thread.
// Regular expressions of the C library (POSIX regex.h, extended syntax): Zig has none in its
// standard library. regex_t is opaque to translate-c (bit fields): the program holds it as 64 bytes.


const std = @import("std");

const RegMatch = extern struct { so: c_int, eo: c_int };
const Regex = extern struct { bytes: [64]u8 align(8) };
extern fn regcomp(re: *Regex, pattern: [*:0]const u8, flags: c_int) c_int;
extern fn regexec(re: *const Regex, s: [*]const u8, n: usize, m: [*]RegMatch, flags: c_int) c_int;
extern fn regfree(re: *Regex) void;
const REG_EXTENDED = 1;
const REG_STARTEND = 4;

const allocator = std.heap.c_allocator;

const VARIANTS = [_][:0]const u8{
    "agggtaaa|tttaccct",         "[cgt]gggtaaa|tttaccc[acg]", "a[act]ggtaaa|tttacc[agt]t",
    "ag[act]gtaaa|tttac[agt]ct", "agg[act]taaa|ttta[agt]cct", "aggg[acg]aaa|ttt[cgt]ccct",
    "agggt[cgt]aa|tt[acg]accct", "agggta[cgt]a|t[acg]taccct", "agggtaa[cgt]|[acg]ttaccct",
};
const IUB = [_][2][:0]const u8{
    .{ "tHa[Nt]", "<4>" },  .{ "aND|caN|Ha[DS]|WaS", "<3>" }, .{ "a[NSt]|BY", "<2>" },
    .{ "<[^>]*>", "|" }, .{ "\\|[^|][^|]*\\|", "-" },
};

fn compile(pattern: [:0]const u8) Regex {
    var re: Regex = undefined;
    if (regcomp(&re, pattern.ptr, REG_EXTENDED) != 0) @panic("bad pattern");
    return re;
}

/// Number of non-overlapping matches of pattern in s (s is followed by a 0 byte).
fn count(pattern: [:0]const u8, s: []const u8) usize {
    var re = compile(pattern);
    defer regfree(&re);
    var n: usize = 0;
    var pos: usize = 0;
    while (pos < s.len) {
        var m = [1]RegMatch{.{ .so = @intCast(pos), .eo = @intCast(s.len) }};
        if (regexec(&re, s.ptr, 1, &m, REG_STARTEND) != 0) break;
        n += 1;
        pos = if (m[0].eo > m[0].so) @intCast(m[0].eo) else @as(usize, @intCast(m[0].eo)) + 1;
    }
    return n;
}

/// s with every non-overlapping match of pattern replaced by replacement, followed by a 0 byte.
fn replace(pattern: [:0]const u8, replacement: []const u8, s: []const u8) ![:0]u8 {
    var re = compile(pattern);
    defer regfree(&re);
    var out: std.ArrayList(u8) = .empty;
    var pos: usize = 0;
    while (pos <= s.len) {
        var m = [1]RegMatch{.{ .so = @intCast(pos), .eo = @intCast(s.len) }};
        if (regexec(&re, s.ptr, 1, &m, REG_STARTEND) != 0) break;
        const so: usize = @intCast(m[0].so);
        const eo: usize = @intCast(m[0].eo);
        try out.appendSlice(allocator, s[pos..so]);
        try out.appendSlice(allocator, replacement);
        if (eo == so) {
            if (eo < s.len) try out.append(allocator, s[eo]);
            pos = eo + 1;
        } else pos = eo;
    }
    if (pos < s.len) try out.appendSlice(allocator, s[pos..]);
    return out.toOwnedSliceSentinel(allocator, 0);
}

/// Task 0: the five replacements, one after the other; task i (1 to 9): variant i - 1.
fn task(i: usize, seq: []const u8) !usize {
    if (i != 0) return count(VARIANTS[i - 1], seq);
    var s: []const u8 = seq;
    for (IUB) |r| {
        const next = try replace(r[0], r[1], s);
        if (s.ptr != seq.ptr) allocator.free(s);
        s = next;
    }
    defer allocator.free(s);
    return s.len;
}

/// BENCH_CPU (benchmark harness) when it holds a positive number, else the processors available.
fn benchCpu() !usize {
    if (std.c.getenv("BENCH_CPU")) |p| {
        const n = std.fmt.parseInt(usize, std.mem.span(p), 10) catch 0;
        if (n > 0) return n;
    }
    return std.Thread.getCpuCount();
}

fn run(seq: []const u8, results: *[10]usize, first: usize, last: usize) void {
    for (first..last) |i| results[i] = task(i, seq) catch @panic("out of memory");
}

pub fn main(init: std.process.Init) !void {
    var stdin_buffer: [1 << 16]u8 = undefined;
    var stdin_reader = std.Io.File.stdin().readerStreaming(init.io, &stdin_buffer);
    const raw = try stdin_reader.interface.allocRemaining(allocator, .unlimited);
    const input = try allocator.dupeSentinel(u8, raw, 0);
    const seq = try replace(">[^\n]*\n|\n", "", input);
    var results: [10]usize = undefined;
    const running = try allocator.alloc(std.Thread, try benchCpu());
    defer allocator.free(running);
    const nt = running.len;
    for (running, 0..) |*t, k| t.* = try std.Thread.spawn(.{}, run, .{ seq, &results, 10 * k / nt, 10 * (k + 1) / nt });
    for (running) |t| t.join();
    var stdout_buffer: [1 << 16]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writerStreaming(init.io, &stdout_buffer);
    const out = &stdout_writer.interface;
    for (VARIANTS, 0..) |v, i| try out.print("{s} {d}\n", .{ v, results[i + 1] });
    try out.print("\n{d}\n{d}\n{d}\n", .{ raw.len, seq.len, results[0] });
    try out.flush();
}
