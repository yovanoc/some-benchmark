// reverse-complement, single table (SPEC.md, annex A.12): the whole standard input read into one
// buffer by allocRemaining, then taken line by line. A header line is written as is; the lines of a
// sequence are compacted in place in that buffer, end to end without their newlines, right after
// their header line. At the next header and at the end, the sequence is complemented through the
// 256-entry COMP table, one lookup per nucleotide read from its end, into an output buffer of lines
// of 60, written in one writeAll (std.Io streaming writer, 64 KiB buffer). One thread.

const std = @import("std");

const LINE = 60;

var comp: [256]u8 = undefined;

// Output lines first..last-1 of the reverse complement of seq.
fn fill(seq: []const u8, out: []u8, first: usize, last: usize) void {
    const len = seq.len;
    for (first..last) |l| {
        const end = @min(LINE * (l + 1), len);
        for (LINE * l..end) |i| out[i + l] = comp[seq[len - 1 - i]];
        out[end + l] = '\n';
    }
}

fn flush(out: *std.Io.Writer, seq: []const u8) !void {
    const lines = (seq.len + LINE - 1) / LINE;
    const buffer = try std.heap.c_allocator.alloc(u8, seq.len + lines);
    defer std.heap.c_allocator.free(buffer);
    fill(seq, buffer, 0, lines);
    try out.writeAll(buffer);
}

pub fn main(init: std.process.Init) !void {
    for (&comp, 0..) |*c, i| c.* = @intCast(i);
    for ("ACBDGHKMNSRUTWVYacbdghkmnsrutwvy", "TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR") |f, t| comp[f] = t;
    var stdin_buffer: [1 << 16]u8 = undefined;
    var stdin_reader = std.Io.File.stdin().readerStreaming(init.io, &stdin_buffer);
    const input = try stdin_reader.interface.allocRemaining(std.heap.c_allocator, .unlimited);
    defer std.heap.c_allocator.free(input);
    var stdout_buffer: [1 << 16]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writerStreaming(init.io, &stdout_buffer);
    const out = &stdout_writer.interface;
    // The sequence being read, compacted in input[start..end]; null before the first header line.
    var seq: ?struct { start: usize, end: usize } = null;
    var pos: usize = 0;
    while (pos < input.len) {
        const eol = std.mem.findScalarPos(u8, input, pos, '\n') orelse input.len;
        const next = @min(eol + 1, input.len);
        if (input[pos] == '>') {
            if (seq) |s| try flush(out, input[s.start..s.end]);
            try out.writeAll(input[pos..next]);
            seq = .{ .start = next, .end = next };
        } else if (seq) |*s| {
            @memmove(input[s.end..][0 .. eol - pos], input[pos..eol]);
            s.end += eol - pos;
        }
        pos = next;
    }
    if (seq) |s| try flush(out, input[s.start..s.end]);
    try out.flush();
}
