// fasta, multi table (SPEC.md, annex A.4): the single program's algorithm, with the random
// sequences in blocks of B = 16384 lines of 60. For each block the main thread steps the one
// generator once per nucleotide, in order; then T threads (BENCH_CPU, created with std.Thread.spawn
// then joined for each block) each choose the nucleotides of a contiguous run of lines, L*t/T to
// L*(t+1)/T, by the single's linear search into the block buffer; then the main thread writes the
// block in one writeAll to the single's stdout writer (64 KiB buffer). The ALU repeat stays on the
// main thread, line by line.

const std = @import("std");

const IM: u32 = 139968;
const IA: u32 = 3877;
const IC: u32 = 29573;
const LINE = 60;
const BLOCK_LINES = 16384;

const ALU = "GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGG" ++
    "GAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGA" ++
    "CCAGCCTGGCCAACATGGTGAAACCCCGTCTCTACTAAAAAT" ++
    "ACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCA" ++
    "GCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAACCCGGG" ++
    "AGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCC" ++
    "AGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA";

var seed: u32 = 42;

fn randomNext() f64 {
    seed = (seed * IA + IC) % IM;
    return @as(f64, @floatFromInt(seed)) / @as(f64, @floatFromInt(IM));
}

fn repeat(out: *std.Io.Writer, header: []const u8, count_in: usize) !void {
    try out.writeAll(header);
    var line: [LINE + 1]u8 = undefined;
    var pos: usize = 0;
    var count = count_in;
    while (count > 0) {
        const n = @min(count, LINE);
        for (line[0..n]) |*c| {
            c.* = ALU[pos];
            pos = if (pos + 1 == ALU.len) 0 else pos + 1;
        }
        line[n] = '\n';
        try out.writeAll(line[0 .. n + 1]);
        count -= n;
    }
}

fn threads(env: *const std.process.Environ.Map) usize {
    if (env.get("BENCH_CPU")) |s| {
        const t = std.fmt.parseInt(usize, s, 10) catch 0;
        if (t > 0) return t;
    }
    return std.Thread.getCpuCount() catch 1;
}

// The lines first to last of a block of m draws r: their nucleotides at byte 61*l of block.
fn lines(r: []const f64, block: []u8, cumulative: []const f64, symbols: []const u8, m: usize, first: usize, last: usize) void {
    const k = symbols.len;
    for (first..last) |l| {
        const start = l * LINE;
        const n = @min(m - start, LINE);
        const line = block[l * (LINE + 1) ..][0 .. n + 1];
        for (line[0..n], r[start..][0..n]) |*c, x| {
            var j: usize = 0;
            while (j < k - 1 and x >= cumulative[j]) j += 1;
            c.* = symbols[j];
        }
        line[n] = '\n';
    }
}

fn random(out: *std.Io.Writer, nt: usize, header: []const u8, symbols: []const u8, probabilities: []const f64, count_in: usize) !void {
    var buffer: [16]f64 = undefined;
    const cumulative = buffer[0..probabilities.len];
    var sum: f64 = 0;
    for (probabilities, cumulative) |p, *c| {
        sum += p;
        c.* = sum;
    }
    try out.writeAll(header);
    const allocator = std.heap.c_allocator;
    const r = try allocator.alloc(f64, BLOCK_LINES * LINE);
    defer allocator.free(r);
    const block = try allocator.alloc(u8, BLOCK_LINES * (LINE + 1));
    defer allocator.free(block);
    const running = try allocator.alloc(std.Thread, nt);
    defer allocator.free(running);
    var count = count_in;
    while (count > 0) {
        const m = @min(count, BLOCK_LINES * LINE);
        const nl = (m + LINE - 1) / LINE;
        for (r[0..m]) |*x| x.* = randomNext();
        for (running, 0..) |*t, i| {
            t.* = try std.Thread.spawn(.{}, lines, .{ r, block, cumulative, symbols, m, nl * i / nt, nl * (i + 1) / nt });
        }
        for (running) |t| t.join();
        try out.writeAll(block[0 .. m + nl]);
        count -= m;
    }
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: usize = if (args.len > 1) try std.fmt.parseInt(usize, args[1], 10) else 1000;
    const nt = threads(init.environ_map);
    var buffer: [1 << 16]u8 = undefined;
    var writer = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const out = &writer.interface;
    try repeat(out, ">ONE Homo sapiens alu\n", n * 2);
    try random(out, nt, ">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY", &.{ 0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02 }, n * 3);
    try random(out, nt, ">THREE Homo sapiens frequency\n", "acgt", &.{ 0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008 }, n * 5);
    try out.flush();
}
