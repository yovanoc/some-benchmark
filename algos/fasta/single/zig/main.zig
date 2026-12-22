// fasta, single table (SPEC.md, annex A.4): the ALU sequence repeated over 2n nucleotides, then 3n
// and 5n nucleotides drawn from the IUB and HOMO probabilities. One linear congruential generator
// (seed 42), stepped once per nucleotide in output order and divided by IM in f64; the nucleotide
// is the first symbol whose cumulative probability exceeds the draw, found by a linear search. Lines
// of 60, each written in one writeAll to the stdout writer with the 64 KiB buffer of the Zig 0.17
// compatibility block (Zig has no default size), on one thread.

const std = @import("std");

const IM: u32 = 139968;
const IA: u32 = 3877;
const IC: u32 = 29573;
const LINE = 60;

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

fn random(out: *std.Io.Writer, header: []const u8, symbols: []const u8, probabilities: []const f64, count_in: usize) !void {
    var buffer: [16]f64 = undefined;
    const cumulative = buffer[0..probabilities.len];
    var sum: f64 = 0;
    for (probabilities, cumulative) |p, *c| {
        sum += p;
        c.* = sum;
    }
    try out.writeAll(header);
    const k = symbols.len;
    var line: [LINE + 1]u8 = undefined;
    var count = count_in;
    while (count > 0) {
        const n = @min(count, LINE);
        for (line[0..n]) |*c| {
            const r = randomNext();
            var j: usize = 0;
            while (j < k - 1 and r >= cumulative[j]) j += 1;
            c.* = symbols[j];
        }
        line[n] = '\n';
        try out.writeAll(line[0 .. n + 1]);
        count -= n;
    }
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const n: usize = if (args.len > 1) try std.fmt.parseInt(usize, args[1], 10) else 1000;
    var buffer: [1 << 16]u8 = undefined;
    var writer = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const out = &writer.interface;
    try repeat(out, ">ONE Homo sapiens alu\n", n * 2);
    try random(out, ">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY", &.{ 0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02 }, n * 3);
    try random(out, ">THREE Homo sapiens frequency\n", "acgt", &.{ 0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008 }, n * 5);
    try out.flush();
}
