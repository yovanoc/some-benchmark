// reverse-complement, single-threaded, the plain algorithm of the single-thread table (see
// single/README.md): the whole standard input read into memory, each sequence gathered without its
// newlines, then complemented one byte at a time through a 256-entry table, from the end, into an
// output buffer of lines of 60, written with one writeAll (Zig 0.17 std.Io streaming writer).

const std = @import("std");

const LINE = 60;

var comp: [256]u8 = undefined;

fn fill(seq: []const u8, out: []u8, first: usize, last: usize) void {
    const len = seq.len;
    for (first..last) |l| {
        const end = @min((l + 1) * LINE, len);
        for (l * LINE..end) |i| out[i + l] = comp[seq[len - 1 - i]];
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
    const from = "ACBDGHKMNSRUTWVYacbdghkmnsrutwvy";
    const to = "TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR";
    for (from, to) |f, t| comp[f] = t;
    var stdin_buffer: [1 << 16]u8 = undefined;
    var stdin_reader = std.Io.File.stdin().readerStreaming(init.io, &stdin_buffer);
    const input = try stdin_reader.interface.allocRemaining(std.heap.c_allocator, .unlimited);
    var stdout_buffer: [1 << 16]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writerStreaming(init.io, &stdout_buffer);
    const out = &stdout_writer.interface;
    const seq = try std.heap.c_allocator.alloc(u8, input.len);
    var len: usize = 0;
    var started = false;
    var pos: usize = 0;
    while (pos < input.len) {
        const end = std.mem.indexOfScalarPos(u8, input, pos, '\n') orelse input.len;
        if (input[pos] == '>') {
            if (started) try flush(out, seq[0..len]);
            started = true;
            len = 0;
            try out.writeAll(input[pos..@min(end + 1, input.len)]);
        } else {
            @memcpy(seq[len .. len + end - pos], input[pos..end]);
            len += end - pos;
        }
        pos = end + 1;
    }
    if (started) try flush(out, seq[0..len]);
    try out.flush();
}
