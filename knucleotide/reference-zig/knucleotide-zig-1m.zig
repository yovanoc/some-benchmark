// Adapted from hanabi1224/Programming-Language-Benchmarks, bench/algorithm/knucleotide/1-m.zig
// (https://github.com/hanabi1224/Programming-Language-Benchmarks), MIT License:
// Copyright (c) 2021 hanabi1224. Permission is hereby granted, free of charge, to any person
// obtaining a copy of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights to use, copy,
// modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to
// permit persons to whom the Software is furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included in all copies or
// substantial portions of the Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY
// KIND, EXPRESS OR IMPLIED.
//
// Adaptations for the Tenor comparison (each marked "Adaptation" below when not mechanical):
// ported to the I/O and argument API of Zig 0.17 (std.io and std.process.args were replaced by
// std.Io; see the compatibility block at the end), managed ArrayList.

const std = @import("std");

const gpa = std.heap.c_allocator;

const Code = struct {
    data: u64,

    pub inline fn encodeByte(c: u8) u2 {
        return @intCast((c >> 1) & 0b11);
    }

    pub inline fn makeMask(frame: usize) u64 {
        return (@as(u64, 1) << @as(u6, @intCast(2 * frame))) - 1;
    }

    pub inline fn push(self: *Code, c: u8, mask: u64) void {
        self.data = ((self.data << 2) | c) & mask;
    }

    pub fn fromStr(s: []const u8) Code {
        const mask = Code.makeMask(s.len);
        var res = Code{ .data = 0 };
        for (s) |c| {
            res.push(Code.encodeByte(c), mask);
        }
        return res;
    }

    pub fn toString(self: Code, frame: usize) ![]const u8 {
        var result = std.array_list.Managed(u8).init(gpa);
        var code = self.data;
        for (0..frame) |_| {
            const c: u8 = switch (@as(u2, @truncate(code))) {
                Code.encodeByte('A') => 'A',
                Code.encodeByte('T') => 'T',
                Code.encodeByte('G') => 'G',
                Code.encodeByte('C') => 'C',
            };
            try result.append(c);
            code >>= 2;
        }
        std.mem.reverse(u8, result.items);
        return result.toOwnedSlice();
    }
};

pub fn readInput() ![]const u8 {
    // Adaptation: the input is standard input, as in the Benchmarks Game (the original opens the
    // file named by its first argument); it is read whole, then the same lines are skipped.
    var stdin_buffer: [1 << 16]u8 = undefined;
    var stdin_reader = std.Io.File.stdin().readerStreaming(compat_io, &stdin_buffer);
    const all = try stdin_reader.interface.allocRemaining(gpa, .unlimited);
    var pos: usize = 0;
    { // skip past first lines starting with '>'
        var i: u8 = 0;
        while (i < 3) : (i += 1) {
            while (all[pos] != '>') pos += 1;
            pos += 1;
        }
        while (all[pos] != '\n') pos += 1;
        pos += 1;
    }

    var buf = all[pos..];
    // In place, remove all newlines from buf and encode nucleotides
    // using only the last 2 bits in each byte.
    {
        var i: usize = 0;
        for (buf) |c| {
            if (c != '\n') {
                // Gives a -> 0x00, c -> 0x01, g -> 0x03, t -> 0x02
                buf[i] = (c >> 1) & 0x03;
                i += 1;
            }
        }
        buf.len = i;
    }
    return buf;
}

const CodeContext = struct {
    pub fn eql(_: CodeContext, a: Code, b: Code) bool { return a.data == b.data; }
    pub fn hash(_: CodeContext, c: Code) u64 { return c.data ^ (c.data >> 7); }
};

const Map = std.HashMapUnmanaged(Code, u32, CodeContext, 45);

fn genMap(taskIndex: usize, from: usize, to: usize, seq: []const u8, frame: usize, maps: []Map) !void {
    const map = &maps[taskIndex];
    const mask = Code.makeMask(frame);
    var code: Code = .{ .data = 0 };
    for (seq[from..][0..frame - 1]) |e| code.push(e, mask);
    for (seq[frame - 1..][from .. to]) |e| {
        code.push(e, mask);
        const kv = try map.getOrPutValue(gpa, code, 0);
        kv.value_ptr.* += 1;
    }
}

const CountCode = struct {
    count: u32,
    code: Code,

    fn lexicalKey(code: Code) u64 {
        // The counting encoding is A,C,T,G; swap the last two digits for sorting.
        return code.data ^ ((code.data >> 1) & 0x5555_5555_5555_5555);
    }

    pub fn dsc(_: void, a: CountCode, b: CountCode) bool {
        const order = std.math.order(a.count, b.count);
        return order == .gt or (order == .eq and lexicalKey(a.code) < lexicalKey(b.code));
    }
};

fn printMap(frame: usize, maps: []const Map) !void {
    const code_limit = 16;
    var counts: [code_limit]u32 = @splat(0);
    var total: u64 = 0;
    for (maps) |map| {
        var iter = map.iterator();
        while (iter.next()) |it| {
            const code = it.key_ptr.*;
            const count = it.value_ptr.*;
            total += count;
            counts[code.data] += count;
        }
    }

    // std.BoundedArray was removed from Zig: an array and its length.
    var cc_items: [code_limit]CountCode = undefined;
    var cc_len: usize = 0;
    for (counts, 0..) |count, code_data| if (count > 0) {
        cc_items[cc_len] = .{ .count = count, .code = .{ .data = @intCast(code_data) } };
        cc_len += 1;
    };
    std.mem.sort(CountCode, cc_items[0..cc_len], {}, CountCode.dsc);

    for (cc_items[0..cc_len]) |c| {
        // Round the exact percentage to three decimals without a float conversion.
        const rounded = (@as(u64, c.count) * 100_000 + total / 2) / total;
        try compatStdout().print("{!s} {d}.{d:0>3}\n", .{
            c.code.toString(frame), rounded / 1000, rounded % 1000,
        });
    }
    try compatStdout().print("\n", .{});
}

fn printOcc(occ: []const u8, maps: []const Map) !void {
    const code = Code.fromStr(occ);
    var total: u32 = 0;
    for (maps) |m| {
        if (m.get(code)) |count| total += count;
    }
    try compatStdout().print("{}\t{s}\n", .{ total, occ });
}

fn runInParallel(task_count: usize, len: usize, comptime f: anytype, args: anytype) !void {
    const tasks = try gpa.alloc(std.Thread, task_count - 1);
    defer gpa.free(tasks);
    const len_per_task = @divTrunc(len, task_count);
    for (tasks, 0..) |*task, i| {
        const first = len_per_task * i;
        const last = first + len_per_task;
        task.* = try std.Thread.spawn(.{}, f, .{ i, first, last } ++ args);
    }
    try @call(.auto, f, .{ tasks.len, tasks.len * len_per_task, len } ++ args);
    for (tasks) |*task| task.join();
}

fn genMaps(seq: []const u8, frame: usize, maps: []Map) !void {
    for (maps) |*m| m.clearAndFree(gpa);
    try runInParallel(maps.len, seq.len - (frame - 1), genMap, .{seq, frame, maps});
}

fn originalMain() !void {
    const seq = try readInput();
    const task_count = try benchCpu();
    const maps = try gpa.alloc(Map, task_count);
    defer gpa.free(maps);
    @memset(maps, .empty);

    try genMaps(seq, 1, maps);
    try printMap(1, maps);
    try genMaps(seq, 2, maps);
    try printMap(2, maps);

    const occs = [_][]const u8{
        "GGT",
        "GGTA",
        "GGTATT",
        "GGTATTTTAATT",
        "GGTATTTTAATTTATAGT",
    };
    for (occs) |occ| {
        try genMaps(seq, occ.len, maps);
        try printOcc(occ, maps);
    }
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

/// BENCH_CPU (benchmark harness) when it holds a positive number, else the processors available.
fn benchCpu() !usize {
    if (std.c.getenv("BENCH_CPU")) |p| {
        const v = std.mem.span(p);
        const n = std.fmt.parseInt(usize, v, 10) catch 0;
        if (n > 0) return n;
    }
    return std.Thread.getCpuCount();
}

pub fn main(init: std.process.Init) !void {
    compat_io = init.io;
    compat_args = try init.minimal.args.toSlice(init.arena.allocator());
    compat_stdout_writer = std.Io.File.stdout().writerStreaming(init.io, &compat_stdout_buffer);
    try originalMain();
    try compat_stdout_writer.interface.flush();
}
