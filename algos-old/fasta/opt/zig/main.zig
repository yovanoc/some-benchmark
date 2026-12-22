// fasta, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table, the
// single-thread algorithm by blocks of 1024 lines; for each block the main thread steps the linear
// congruential generator once per nucleotide, BENCH_CPU threads (contiguous runs of lines, created
// then joined for every block) choose the nucleotides by the linear search of the single program,
// then the main thread writes the block. A lookup table indexed by the generator state would
// replace the linear search, i.e. change the work (see the criterion in SPEC.md, section 5.4): the
// program is the one of the multi-thread table.

const std = @import("std");

const IM: u32 = 139968;
const IA: u32 = 3877;
const IC: u32 = 29573;
const LINE = 60;
const BLOCK_LINES = 1024;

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

fn lines(r: []const f64, block: []u8, cumulative: []const f64, symbols: []const u8, m: usize, first: usize, last: usize) void {
    const k = symbols.len;
    for (first..last) |l| {
        const start = l * LINE;
        const n = @min(m - start, LINE);
        const at = l * (LINE + 1);
        for (0..n) |i| {
            const x = r[start + i];
            var j: usize = 0;
            while (j < k - 1 and x >= cumulative[j]) j += 1;
            block[at + i] = symbols[j];
        }
        block[at + n] = '\n';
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

fn random(out: *std.Io.Writer, header: []const u8, comptime symbols: []const u8, probabilities: [symbols.len]f64, count_in: usize) !void {
    var cumulative: [symbols.len]f64 = undefined;
    var sum: f64 = 0;
    for (probabilities, 0..) |p, i| {
        sum += p;
        cumulative[i] = sum;
    }
    try out.writeAll(header);
    const allocator = std.heap.c_allocator;
    const running = try allocator.alloc(std.Thread, try benchCpu());
    defer allocator.free(running);
    const nt = running.len;
    const r = try allocator.alloc(f64, BLOCK_LINES * LINE);
    defer allocator.free(r);
    const block = try allocator.alloc(u8, BLOCK_LINES * (LINE + 1));
    defer allocator.free(block);
    var count = count_in;
    while (count > 0) {
        const m = @min(count, BLOCK_LINES * LINE);
        const nl = (m + LINE - 1) / LINE;
        for (r[0..m]) |*x| x.* = randomNext();
        for (running, 0..) |*t, k| {
            t.* = try std.Thread.spawn(.{}, lines, .{ r, block, &cumulative, symbols, m, nl * k / nt, nl * (k + 1) / nt });
        }
        for (running) |t| t.join();
        try out.writeAll(block[0 .. m + nl]);
        count -= m;
    }
}

fn originalMain() !void {
    const out = compatStdout();
    var arg_it = compatArgs();
    _ = arg_it.skip();
    const n: usize = if (arg_it.next()) |a| try std.fmt.parseInt(usize, a, 10) else 1000;
    try repeat(out, ">ONE Homo sapiens alu\n", n * 2);
    try random(out, ">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY", .{ 0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02 }, n * 3);
    try random(out, ">THREE Homo sapiens frequency\n", "acgt", .{ 0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008 }, n * 5);
}

// ---- Adaptation: Zig 0.17 compatibility (std.Io replaces std.io and std.process.args) ----
var compat_io: std.Io = undefined;
var compat_args: []const [:0]const u8 = &.{};
var compat_stdout_buffer: [1 << 16]u8 = undefined;
var compat_stdout_writer: std.Io.File.Writer = undefined;

const CompatArgs = struct {
    i: usize = 0,
    fn skip(self: *CompatArgs) bool {
        if (self.i >= compat_args.len) return false;
        self.i += 1;
        return true;
    }
    fn next(self: *CompatArgs) ?[:0]const u8 {
        if (self.i >= compat_args.len) return null;
        self.i += 1;
        return compat_args[self.i - 1];
    }
};

fn compatArgs() CompatArgs {
    return .{};
}

fn compatStdout() *std.Io.Writer {
    return &compat_stdout_writer.interface;
}

pub fn main(init: std.process.Init) !void {
    compat_io = init.io;
    compat_args = try init.minimal.args.toSlice(init.arena.allocator());
    compat_stdout_writer = std.Io.File.stdout().writerStreaming(init.io, &compat_stdout_buffer);
    try originalMain();
    try compat_stdout_writer.interface.flush();
}
