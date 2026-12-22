// regexredux, écosystème, eco-single (SPEC.md, annex A.11), with the POSIX regular expressions of
// the C library (regex.h, extended syntax, default options; Zig has none in its standard library),
// each pattern compiled where it is used, and REG_STARTEND with the end of the text on every
// regexec: the whole standard input is read, the headers and newlines removed (">[^\n]*\n|\n"
// replaced by nothing: the POSIX "." matches a newline), then the ten tasks run one after the
// other on that sequence: tasks 1 to 9 count the non-overlapping matches of the nine variants,
// task 0 applies the five IUB replacements one after the other and keeps the final length. One
// thread.

const std = @import("std");
const builtin = @import("builtin");

// regex.h, declared by hand (Zig 0.17 has no @cImport). regex_t stays opaque: 64 bytes hold
// glibc's (64 on x86-64) and macOS's (32). regoff_t is an int in glibc, an off_t in macOS.
const regex_t = extern struct { opaque_bytes: [64]u8 align(8) };
const regoff_t = if (builtin.os.tag.isDarwin()) i64 else c_int;
const regmatch_t = extern struct { rm_so: regoff_t, rm_eo: regoff_t };
const REG_EXTENDED = 1;
const REG_STARTEND = 4;
extern fn regcomp(preg: *regex_t, pattern: [*:0]const u8, cflags: c_int) c_int;
extern fn regexec(preg: *const regex_t, string: [*]const u8, nmatch: usize, pmatch: *regmatch_t, eflags: c_int) c_int;
extern fn regfree(preg: *regex_t) void;

const allocator = std.heap.c_allocator;

const VARIANTS = [9][:0]const u8{
    "agggtaaa|tttaccct",         "[cgt]gggtaaa|tttaccc[acg]", "a[act]ggtaaa|tttacc[agt]t",
    "ag[act]gtaaa|tttac[agt]ct", "agg[act]taaa|ttta[agt]cct", "aggg[acg]aaa|ttt[cgt]ccct",
    "agggt[cgt]aa|tt[acg]accct", "agggta[cgt]a|t[acg]taccct", "agggtaa[cgt]|[acg]ttaccct",
};
const IUB = [5][2][:0]const u8{
    .{ "tHa[Nt]", "<4>" }, .{ "aND|caN|Ha[DS]|WaS", "<3>" }, .{ "a[NSt]|BY", "<2>" },
    .{ "<[^>]*>", "|" },   .{ "\\|[^|][^|]*\\|", "-" },
};

fn compile(re: *regex_t, pattern: [:0]const u8) void {
    if (regcomp(re, pattern, REG_EXTENDED) != 0) @panic("bad pattern");
}

/// The first match of re in s from pos on. REG_STARTEND bounds the text: without it, regexec
/// would measure the rest of the text (strlen) on every call.
fn next(re: *const regex_t, s: []const u8, pos: usize, m: *regmatch_t) bool {
    m.* = .{ .rm_so = @intCast(pos), .rm_eo = @intCast(s.len) };
    return regexec(re, s.ptr, 1, m, REG_STARTEND) == 0;
}

/// Number of non-overlapping matches of pattern in s, from left to right (no pattern of the
/// annex matches the empty string).
fn count(pattern: [:0]const u8, s: []const u8) usize {
    var re: regex_t = undefined;
    compile(&re, pattern);
    defer regfree(&re);
    var m: regmatch_t = undefined;
    var n: usize = 0;
    var pos: usize = 0;
    while (next(&re, s, pos, &m)) : (pos = @intCast(m.rm_eo)) n += 1;
    return n;
}

/// s with each non-overlapping match of pattern replaced by r.
fn replace(pattern: [:0]const u8, r: []const u8, s: []const u8) !std.ArrayList(u8) {
    var re: regex_t = undefined;
    compile(&re, pattern);
    defer regfree(&re);
    var out = try std.ArrayList(u8).initCapacity(allocator, s.len);
    errdefer out.deinit(allocator);
    var m: regmatch_t = undefined;
    var pos: usize = 0;
    while (next(&re, s, pos, &m)) : (pos = @intCast(m.rm_eo)) {
        try out.appendSlice(allocator, s[pos..@intCast(m.rm_so)]);
        try out.appendSlice(allocator, r);
    }
    try out.appendSlice(allocator, s[pos..]);
    return out;
}

/// Task 0: the length after the five IUB replacements; task i (1 to 9): the matches of variant
/// i - 1.
fn task(i: usize, seq: []const u8) !usize {
    if (i > 0) return count(VARIANTS[i - 1], seq);
    var s: std.ArrayList(u8) = .empty;
    defer s.deinit(allocator);
    for (IUB, 0..) |iub, k| {
        const replaced = try replace(iub[0], iub[1], if (k == 0) seq else s.items);
        s.deinit(allocator);
        s = replaced;
    }
    return s.items.len;
}

pub fn main(init: std.process.Init) !void {
    var stdin_buffer: [1 << 16]u8 = undefined;
    var stdin_reader = std.Io.File.stdin().readerStreaming(init.io, &stdin_buffer);
    const input = try stdin_reader.interface.allocRemaining(allocator, .unlimited);
    const seq = try replace(">[^\n]*\n|\n", "", input);
    var results: [10]usize = undefined;
    for (1..10) |i| results[i] = try task(i, seq.items);
    results[0] = try task(0, seq.items);
    var stdout_buffer: [1 << 16]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writerStreaming(init.io, &stdout_buffer);
    const out = &stdout_writer.interface;
    for (VARIANTS, results[1..]) |variant, result| try out.print("{s} {d}\n", .{ variant, result });
    try out.print("\n{d}\n{d}\n{d}\n", .{ input.len, seq.items.len, results[0] });
    try out.flush();
}
