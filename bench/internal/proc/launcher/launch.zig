// launch: runs a measured program for bench (proc.Measure) and reports its resources.
//
//   launch PROGRAM [ARG...]
//
// It creates the program by a real fork(), runs it with the standard input, output and
// environment it was given (PROGRAM is looked up in PATH when it has no slash), waits for it with
// wait4() and writes on file descriptor 3 one line "STATUS UTIME_US STIME_US MAXRSS_KB": the wait
// status and the rusage of the program. A program that cannot be run exits with status 127.
//
// Why not let bench (Go) start the program itself: Go starts a process by vfork (CLONE_VM), and
// Linux then counts in its ru_maxrss the peak resident set of the parent, bench, at the exec (about
// 8 MiB): ru_maxrss is the maximum of both, not a sum, so it cannot be subtracted afterwards. After
// a real fork from this program, the peak starts from the pages of this one: no libc, no allocator,
// only raw system calls, compiled static and small, a few dozen KiB at most.
const std = @import("std");
const linux = std.os.linux;

const Argv = [*:null]const ?[*:0]const u8;

fn fail(msg: []const u8) u8 {
    _ = linux.write(2, msg.ptr, msg.len);
    return 2;
}

/// The value of the variable name in env, or null.
fn getenv(env: Argv, name: []const u8) ?[*:0]const u8 {
    var i: usize = 0;
    while (env[i]) |e| : (i += 1) {
        const s = std.mem.span(e);
        if (s.len > name.len and s[name.len] == '=' and std.mem.eql(u8, s[0..name.len], name)) return e + name.len + 1;
    }
    return null;
}

/// In the child: exec argv[0], through PATH when it has no slash, as execvp does. Returns only on
/// failure.
fn exec(argv: Argv, env: Argv) void {
    const name = std.mem.span(argv[0].?);
    if (std.mem.indexOfScalar(u8, name, '/') != null) {
        _ = linux.execve(argv[0].?, argv, env);
        return;
    }
    const path = std.mem.span(getenv(env, "PATH") orelse "/usr/local/bin:/usr/bin:/bin");
    var buf: [4096]u8 = undefined;
    var dirs = std.mem.splitScalar(u8, path, ':');
    while (dirs.next()) |d| {
        const dir = if (d.len == 0) "." else d;
        if (dir.len + 1 + name.len + 1 > buf.len) continue;
        @memcpy(buf[0..dir.len], dir);
        buf[dir.len] = '/';
        @memcpy(buf[dir.len + 1 ..][0..name.len], name);
        buf[dir.len + 1 + name.len] = 0;
        const r = linux.execve(@ptrCast(&buf), argv, env);
        switch (linux.errno(r)) {
            .NOENT, .NOTDIR, .ACCES, .PERM, .NAMETOOLONG, .LOOP => continue,
            else => return,
        }
    }
}

/// Appends n in decimal and then the separator c.
fn put(buf: []u8, at: *usize, n: i64, c: u8) void {
    var digits: [24]u8 = undefined;
    var v: u64 = @abs(n);
    var k: usize = digits.len;
    while (true) {
        k -= 1;
        digits[k] = '0' + @as(u8, @intCast(v % 10));
        v /= 10;
        if (v == 0) break;
    }
    if (n < 0) {
        k -= 1;
        digits[k] = '-';
    }
    const d = digits[k..];
    @memcpy(buf[at.*..][0..d.len], d);
    at.* += d.len;
    buf[at.*] = c;
    at.* += 1;
}

fn micro(t: linux.timeval) i64 {
    return @as(i64, t.sec) * 1_000_000 + @as(i64, t.usec);
}

pub fn main(init: std.process.Init.Minimal) u8 {
    const args = init.args.vector;
    if (args.len < 2) return fail("usage: launch PROGRAM [ARG...]\n");
    // The argument vector the kernel gave, ended by a null pointer: the program's starts at 1.
    const argv: Argv = @ptrCast(args.ptr + 1);
    const env: Argv = init.environ.block.slice.ptr;

    // The report goes to fd 3, which the program does not inherit.
    if (linux.errno(linux.fcntl(3, linux.F.SETFD, linux.FD_CLOEXEC)) != .SUCCESS) return fail("launch: fd 3 is not open\n");

    const pid = linux.fork();
    if (linux.errno(pid) != .SUCCESS) return fail("launch: fork failed\n");
    if (pid == 0) {
        exec(argv, env);
        linux.exit_group(127);
    }

    var status: i32 = 0;
    var ru: linux.rusage = undefined;
    while (true) {
        const r = linux.wait4(@intCast(pid), &status, 0, &ru);
        switch (linux.errno(r)) {
            .SUCCESS => break,
            .INTR => continue,
            else => return fail("launch: wait4 failed\n"),
        }
    }

    var buf: [128]u8 = undefined;
    var n: usize = 0;
    put(&buf, &n, status, ' ');
    put(&buf, &n, micro(ru.utime), ' ');
    put(&buf, &n, micro(ru.stime), ' ');
    put(&buf, &n, ru.maxrss, '\n');
    _ = linux.write(3, &buf, n);
    return 0;
}
