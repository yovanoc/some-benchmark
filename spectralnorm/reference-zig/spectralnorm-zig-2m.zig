// Adapted from hanabi1224/Programming-Language-Benchmarks, bench/algorithm/spectral-norm/2-m.zig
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

const vec4 = @Vector(4, f64);
fn vec1to4(f: f64) vec4 {
    return @splat(f);
}

fn runInParallel(tasks: []std.Thread, len: usize, comptime f: anytype, args: anytype) !void {
    const len_per_task = @divTrunc(len, tasks.len + 1);
    for (tasks, 0..) |*task, i| {
        const first = len_per_task * i;
        const last = first + len_per_task;
        task.* = try std.Thread.spawn(.{}, f, .{ first, last } ++ args);
    }
    @call(.auto, f, .{ tasks.len * len_per_task, len } ++ args);
    for (tasks) |*task| task.join();
}

fn baseIdx(i: vec4) vec4 {
    @setFloatMode(.optimized);
    return i * (i + vec1to4(1)) * vec1to4(0.5) + vec1to4(1);
}

fn multAvGeneric(comptime transpose: bool, first: usize, dst: []vec4, src: []const vec4, n: usize) void {
    @setFloatMode(.optimized);
    const srcVals = std.mem.bytesAsSlice(f64, std.mem.sliceAsBytes(src))[0..n];
    var ti = vec1to4(@as(f64, @floatFromInt(first * 4))) + if (transpose) vec4{ 1, 2, 3, 4 } else vec4{ 0, 1, 2, 3 };
    for (dst) |*res| {
        var idx = if (transpose) baseIdx(ti - vec1to4(1)) else baseIdx(ti) + ti;
        var sum = vec1to4(0);
        for (srcVals, 0..) |u, j| {
            sum += vec1to4(u) / idx;
            idx += ti + vec1to4(@as(f64, @floatFromInt(j + 1)));
        }
        res.* = sum;
        ti += vec1to4(4);
    }
}

fn multAv(first: usize, last: usize, dst: []vec4, src: []const vec4, n: usize) void {
    return multAvGeneric(false, first, dst[first..last], src, n);
}

fn multAtv(first: usize, last: usize, dst: []vec4, src: []const vec4, n: usize) void {
    return multAvGeneric(true, first, dst[first..last], src, n);
}

fn multAtAv(tasks: []std.Thread, dest: []vec4, src: []const vec4, temp: []vec4, n: usize) !void {
    std.debug.assert(dest.len == src.len and src.len == temp.len);
    try runInParallel(tasks, dest.len, multAv, .{ temp, src, n });
    try runInParallel(tasks, dest.len, multAtv, .{ dest, temp, n });
}

fn setOnes(first: usize, last: usize, dst: []vec4) void {
    for (dst[first..last]) |*v| v.* = vec1to4(1);
}

fn aggregateResults(first: usize, last: usize, u: []const vec4, v: []const vec4, total_vbv: *f64, total_vv: *f64) void {
    @setFloatMode(.optimized);
    var vbv = vec1to4(0);
    var vv = vec1to4(0);
    for (v[first..last], 0..) |f, i| {
        vbv += u[first + i] * f;
        vv += f * f;
    }
    _ = @atomicRmw(f64, total_vbv, .Add, @reduce(.Add, vbv), .seq_cst);
    _ = @atomicRmw(f64, total_vv, .Add, @reduce(.Add, vv), .seq_cst);
}

fn originalMain() !void {
    const n = try get_n();
    if (n == 0) return error.InvalidDimension;
    const vector_len = @typeInfo(vec4).vector.len;
    const len = n / vector_len + @intFromBool(n % vector_len != 0);

    const allocator = std.heap.c_allocator;
    const u = try allocator.alloc(vec4, len);
    defer allocator.free(u);
    const v = try allocator.alloc(vec4, len);
    defer allocator.free(v);
    const temp = try allocator.alloc(vec4, len);
    defer allocator.free(temp);

    const task_count = try benchCpu();
    const tasks = try allocator.alloc(std.Thread, task_count - 1);
    defer allocator.free(tasks);

    try runInParallel(tasks, u.len, setOnes, .{u});

    var times: usize = 0;
    while (times < 10) : (times += 1) {
        try multAtAv(tasks, v, u, temp, n);
        try multAtAv(tasks, u, v, temp, n);
    }

    var vbv: f64 = 0;
    var vv: f64 = 0;
    try runInParallel(tasks, n / vector_len, aggregateResults, .{ u, v, &vbv, &vv });
    const u_vals = std.mem.bytesAsSlice(f64, std.mem.sliceAsBytes(u));
    const v_vals = std.mem.bytesAsSlice(f64, std.mem.sliceAsBytes(v));
    for (n / vector_len * vector_len..n) |i| {
        vbv += u_vals[i] * v_vals[i];
        vv += v_vals[i] * v_vals[i];
    }
    const res = std.math.sqrt(vbv / vv);

    const stdout = compatStdout();
    try stdout.print("{d:.9}\n", .{res});
}

fn get_n() !usize {
    var arg_it = compatArgs();
    _ = arg_it.skip();
    const arg = arg_it.next() orelse return 100;
    return try std.fmt.parseInt(usize, arg, 10);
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
