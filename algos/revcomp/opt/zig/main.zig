// reverse-complement, opt table (SPEC.md §5.4, annex A.12): a copy of the multi program, as §5.4
// allows when no family gains 3 %; the trials and their measurements are in JOURNAL.md. Filling
// and writing a sequence while the main thread compacts the next (family 1) took 0.988 × the
// multi's time on the bench machine: the time goes to reading and writing, and three sequences
// leave little to overlap (the same in C# and Tenor, JOURNAL.md). There is no structure to
// lay out, no call to inline and nothing allocated per item. The multi's description follows.
//
// reverse-complement, multi table (SPEC.md, annex A.12): the single program's algorithm (the whole
// input read into one buffer by allocRemaining, each sequence compacted in place after its header
// line, one COMP lookup per nucleotide read from the end, each sequence written in one writeAll),
// with the output of each sequence filled by T threads (BENCH_CPU, std.Thread.spawn then join for
// each sequence), thread t taking the contiguous output lines L*t/T to L*(t+1)/T. Reading,
// splitting into lines and writing stay on the main thread.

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

// BENCH_CPU when it holds a positive integer, else the number of logical processors.
fn threads(environ: *std.process.Environ.Map) !usize {
    if (environ.get("BENCH_CPU")) |s| {
        const t = std.fmt.parseInt(usize, s, 10) catch 0;
        if (t > 0) return t;
    }
    return std.Thread.getCpuCount();
}

// running: one handle per thread, T in all.
fn flush(out: *std.Io.Writer, seq: []const u8, running: []std.Thread) !void {
    const lines = (seq.len + LINE - 1) / LINE;
    const buffer = try std.heap.c_allocator.alloc(u8, seq.len + lines);
    defer std.heap.c_allocator.free(buffer);
    const nt = running.len;
    {
        var spawned: usize = 0;
        defer for (running[0..spawned]) |t| t.join();
        while (spawned < nt) : (spawned += 1) {
            running[spawned] = try std.Thread.spawn(.{}, fill, .{ seq, buffer, lines * spawned / nt, lines * (spawned + 1) / nt });
        }
    }
    try out.writeAll(buffer);
}

pub fn main(init: std.process.Init) !void {
    const running = try std.heap.c_allocator.alloc(std.Thread, try threads(init.environ_map));
    defer std.heap.c_allocator.free(running);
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
            if (seq) |s| try flush(out, input[s.start..s.end], running);
            try out.writeAll(input[pos..next]);
            seq = .{ .start = next, .end = next };
        } else if (seq) |*s| {
            @memmove(input[s.end..][0 .. eol - pos], input[pos..eol]);
            s.end += eol - pos;
        }
        pos = next;
    }
    if (seq) |s| try flush(out, input[s.start..s.end], running);
    try out.flush();
}
