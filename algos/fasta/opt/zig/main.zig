// fasta, opt table (SPEC.md §5.4, annex A.4): the single program's algorithm and output (one
// generator stepped once per nucleotide in output order, a linear search in the cumulative
// probabilities), with standard threads in a free split (family 1). The random sequences go by
// blocks of 16384 lines of 60, in a pipeline whose three stages run at once: one thread draws block
// k+1, the main thread writes block k-1 in one writeAll to the single's stdout writer (64 KiB
// buffer), and every thread that is free chooses the nucleotides of block k, taking the next run of
// 256 lines from an atomic counter. The generator, sequential, sets the pace; in the multi program
// the search and the write wait for it, here they run beside it. At most BENCH_CPU threads
// (std.Thread), created then joined for each block; with one, the stages run in turn on the main
// thread. The ALU repeat stays on the main thread, line by line.

const std = @import("std");

const IM: u32 = 139968;
const IA: u32 = 3877;
const IC: u32 = 29573;
const LINE = 60;
const BLOCK = 16384 * LINE;
const RUN_LINES = 256;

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

fn draw(r: []f64) void {
    for (r) |*x| x.* = randomNext();
}

// Block k: its m draws r and its text of L lines of 61 bytes, cut into runs of RUN_LINES lines that
// the threads take one by one.
const Block = struct {
    r: []const f64,
    text: []u8,
    cumulative: []const f64,
    symbols: []const u8,
    m: usize,
    lines: usize,
    runs: usize,
    taken: std.atomic.Value(usize) = .init(0),
};

fn search(b: *Block) void {
    const k = b.symbols.len;
    while (true) {
        const run = b.taken.fetchAdd(1, .monotonic);
        if (run >= b.runs) return;
        for (run * RUN_LINES..@min((run + 1) * RUN_LINES, b.lines)) |l| {
            const start = l * LINE;
            const n = @min(b.m - start, LINE);
            const line = b.text[l * (LINE + 1) ..][0 .. n + 1];
            for (line[0..n], b.r[start..][0..n]) |*c, x| {
                var j: usize = 0;
                while (j < k - 1 and x >= b.cumulative[j]) j += 1;
                c.* = b.symbols[j];
            }
            line[n] = '\n';
        }
    }
}

fn drawThenSearch(b: *Block, next: []f64) void {
    draw(next);
    search(b);
}

fn random(out: *std.Io.Writer, nt: usize, header: []const u8, symbols: []const u8, probabilities: []const f64, count: usize) !void {
    var buffer: [16]f64 = undefined;
    const cumulative = buffer[0..probabilities.len];
    var sum: f64 = 0;
    for (probabilities, cumulative) |p, *c| {
        sum += p;
        c.* = sum;
    }
    try out.writeAll(header);
    const allocator = std.heap.c_allocator;
    const size = @min(count, BLOCK);
    const bytes = size + (size + LINE - 1) / LINE;
    var r = try allocator.alloc(f64, size);
    defer allocator.free(r);
    var r_next = try allocator.alloc(f64, size);
    defer allocator.free(r_next);
    var text = try allocator.alloc(u8, bytes);
    defer allocator.free(text);
    var text_prev = try allocator.alloc(u8, bytes);
    defer allocator.free(text_prev);
    const running = try allocator.alloc(std.Thread, nt - 1);
    defer allocator.free(running);
    var prev: usize = 0;
    draw(r);
    var start: usize = 0;
    while (start < count) {
        const m = @min(count - start, BLOCK);
        const next = r_next[0..@min(count - start - m, BLOCK)];
        const nl = (m + LINE - 1) / LINE;
        var b: Block = .{ .r = r[0..m], .text = text, .cumulative = cumulative, .symbols = symbols, .m = m, .lines = nl, .runs = (nl + RUN_LINES - 1) / RUN_LINES };
        if (nt > 1) {
            running[0] = try std.Thread.spawn(.{}, drawThenSearch, .{ &b, next });
            for (running[1..]) |*t| t.* = try std.Thread.spawn(.{}, search, .{&b});
        } else {
            draw(next);
        }
        // Joined before the error goes up: the threads use b and the buffers.
        const written = out.writeAll(text_prev[0..prev]);
        search(&b);
        for (running) |t| t.join();
        try written;
        std.mem.swap([]f64, &r, &r_next);
        std.mem.swap([]u8, &text, &text_prev);
        prev = m + nl;
        start += m;
    }
    try out.writeAll(text_prev[0..prev]);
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
