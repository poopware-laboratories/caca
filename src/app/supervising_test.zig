//! Tests for `supervising.zig`, the parent that runs the editor as its
//! child. Each test forks the test process: the child does only what is
//! safe after a fork (raw mode, a signal to itself, `_exit`), playing an
//! editor that exits, dies or stops; the parent is the code under test.

const std = @import("std");
const supervising = @import("supervising.zig");
const term = @import("../term.zig");

const posix = std.posix;
const io = std.testing.io;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

extern "c" fn pause() c_int;

const Pty = term.TestPty;

/// Stops nothing, as the test process must not stop: continues the
/// child, as a shell's `fg` would, and counts the stops.
const Stops = struct {
    var count: usize = 0;
    fn stop(child: posix.pid_t) void {
        count += 1;
        _ = std.c.kill(child, .CONT);
    }
};

/// Stops the editor that catches it, as caca does with SIGTSTP. A stop
/// signal left to its default action is discarded where the test
/// process's group is orphaned (CI, `setsid`: POSIX, "orphaned process
/// group"); SIGSTOP never is. It is sent to the process, not raised at
/// the thread: Apple's `raise` is `pthread_kill`, which takes a lock
/// that a handler can catch held, and the stop never comes.
fn stopSelf(_: posix.SIG) callconv(.c) void {
    _ = std.c.kill(std.c.getpid(), .STOP);
}

/// The fake editor, waiting for the signal the parent sends on. An alarm
/// ends it after five seconds, so a signal that never comes fails the
/// test on the code it saw instead of hanging the suite.
fn waitToBeEnded() noreturn {
    _ = std.c.alarm(5);
    while (true) _ = pause();
}

/// Watches the child as the editor's parent does, from `dir`, the editor
/// started on `path`.
fn watch(p: supervising.Parent, dir: std.Io.Dir, path: ?[]const u8, err: *std.Io.Writer) u8 {
    return p.watch(io, dir, path, err, Stops.stop);
}

test "supervising: an editor's exit passes its code through, and says nothing" {
    const pty: Pty = try .open();
    defer pty.close();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const p = supervising.start(pty.slave, pty.slave) orelse std.c._exit(3);
    var buf: [256]u8 = undefined;
    var err: std.Io.Writer = .fixed(&buf);
    try expectEqual(3, watch(p, tmp.dir, "f", &err));
    try expectEqualStrings("", err.buffered());
}

test "supervising: an editor killed in raw mode leaves the terminal as it was, and says where its changes are" {
    const pty: Pty = try .open();
    defer pty.close();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = ".f.journal", .data = "" });
    const before = try term.attr.get(pty.slave);
    const p = supervising.start(pty.slave, pty.slave) orelse {
        // The editor, raw, gone without a word.
        term.attr.set(pty.slave, term.raw.makeRaw(before)) catch {};
        _ = std.c.raise(.KILL);
        unreachable;
    };
    var buf: [512]u8 = undefined;
    var err: std.Io.Writer = .fixed(&buf);
    try expectEqual(137, watch(p, tmp.dir, "f", &err));
    try expectEqualStrings(
        "caca: the editor was killed by signal 9 (KILL); its unsaved changes are in \".f.journal\": open \"f\" again and :recover\n",
        err.buffered(),
    );
    const after = try term.attr.get(pty.slave);
    try expect(std.meta.eql(before, after));
    var out: [256]u8 = undefined;
    try expectEqualStrings(term.modes.leave, try pty.output(&out));
}

test "supervising: without a journal beside its file, the message points to any other" {
    const pty: Pty = try .open();
    defer pty.close();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const p = supervising.start(pty.slave, pty.slave) orelse {
        // A crash past any handler: the test runner's own, inherited
        // through the fork, is taken off first.
        const dfl: posix.Sigaction = .{ .handler = .{ .handler = posix.SIG.DFL }, .mask = posix.sigemptyset(), .flags = 0 };
        posix.sigaction(.SEGV, &dfl, null);
        _ = std.c.raise(.SEGV);
        unreachable;
    };
    var buf: [512]u8 = undefined;
    var err: std.Io.Writer = .fixed(&buf);
    try expectEqual(139, watch(p, tmp.dir, null, &err));
    try expect(std.mem.endsWith(u8, err.buffered(), "a file it changed and did not save has a journal beside it: open it again and :recover\n"));
}

test "supervising: an editor that stops is followed, then waited for again" {
    const pty: Pty = try .open();
    defer pty.close();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    Stops.count = 0;
    const p = supervising.start(pty.slave, pty.slave) orelse {
        _ = std.c.raise(.STOP);
        _ = std.c.raise(.STOP);
        std.c._exit(4);
    };
    var buf: [64]u8 = undefined;
    var err: std.Io.Writer = .fixed(&buf);
    try expectEqual(4, watch(p, tmp.dir, "f", &err));
    try expectEqual(2, Stops.count);
}

test "supervising: an end or a stop asked of the parent goes to the editor" {
    const pty: Pty = try .open();
    defer pty.close();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const p = supervising.start(pty.slave, pty.slave) orelse waitToBeEnded();
    // Sent to this process, which forwards it: the child, with no
    // handler of its own, ends by it.
    _ = std.c.kill(std.c.getpid(), .TERM);
    var buf: [256]u8 = undefined;
    var err: std.Io.Writer = .fixed(&buf);
    try expectEqual(143, watch(p, tmp.dir, null, &err));
    // Once the editor is over, they are this process's own again.
    var act: posix.Sigaction = undefined;
    posix.sigaction(.TERM, null, &act);
    try expectEqual(posix.SIG.DFL, act.handler.handler);
}

test "supervising: a hang-up sent to the parent reaches the editor too" {
    const pty: Pty = try .open();
    defer pty.close();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const p = supervising.start(pty.slave, pty.slave) orelse waitToBeEnded();
    _ = std.c.kill(std.c.getpid(), .HUP);
    var buf: [256]u8 = undefined;
    var err: std.Io.Writer = .fixed(&buf);
    try expectEqual(129, watch(p, tmp.dir, null, &err));
}

test "supervising: without a terminal there is no parent, and nothing is forked" {
    const null_fd = try posix.openatZ(posix.AT.FDCWD, "/dev/null", .{ .ACCMODE = .RDWR }, 0);
    defer _ = std.c.close(null_fd);
    try expectEqual(null, supervising.start(null_fd, null_fd));
    // No child to wait for.
    try expectEqual(-1, std.c.waitpid(-1, null, posix.W.NOHANG));
}

test "supervising: an interrupt or a quit asked of the parent goes to the editor" {
    for ([_]posix.SIG{ .INT, .QUIT }) |sig| {
        const pty: Pty = try .open();
        defer pty.close();
        var tmp = std.testing.tmpDir(.{});
        defer tmp.cleanup();
        const p = supervising.start(pty.slave, pty.slave) orelse waitToBeEnded();
        _ = std.c.kill(std.c.getpid(), sig);
        var buf: [256]u8 = undefined;
        var err: std.Io.Writer = .fixed(&buf);
        try expectEqual(128 + @as(u8, @intCast(@backingInt(sig))), watch(p, tmp.dir, null, &err));
    }
}

/// Ends the stopped editor rather than continuing it, counting the stop.
const EndOnStop = struct {
    var count: usize = 0;
    fn stop(child: posix.pid_t) void {
        count += 1;
        _ = std.c.kill(child, .KILL);
        _ = std.c.kill(child, .CONT);
    }
};

test "supervising: a stop asked of the parent stops the editor, and is followed" {
    const pty: Pty = try .open();
    defer pty.close();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    EndOnStop.count = 0;
    // The editor's handler, set before the fork so it is there before
    // the signal comes; the parent's own replaces it here.
    const catching: posix.Sigaction = .{ .handler = .{ .handler = stopSelf }, .mask = posix.sigemptyset(), .flags = 0 };
    posix.sigaction(.TSTP, &catching, null);
    const p = supervising.start(pty.slave, pty.slave) orelse waitToBeEnded();
    // Not this process: the editor, with no handler of its own, stops.
    _ = std.c.kill(std.c.getpid(), .TSTP);
    var buf: [256]u8 = undefined;
    var err: std.Io.Writer = .fixed(&buf);
    try expectEqual(137, p.watch(io, tmp.dir, null, &err, EndOnStop.stop));
    try expectEqual(1, EndOnStop.count);
}

test "supervising: an editor that cannot be waited for is a failure, said by nothing" {
    const pty: Pty = try .open();
    defer pty.close();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    // Not a child of this process: waiting for it fails at once.
    const p: supervising.Parent = .{ .child = std.c.getppid(), .in = pty.slave, .out = pty.slave, .settings = try term.attr.get(pty.slave) };
    var buf: [64]u8 = undefined;
    var err: std.Io.Writer = .fixed(&buf);
    try expectEqual(1, watch(p, tmp.dir, "f", &err));
    try expectEqualStrings("", err.buffered());
}

test "supervising: a file whose journal's name would be too long has its journal pointed to" {
    const pty: Pty = try .open();
    defer pty.close();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var long: [std.Io.Dir.max_path_bytes]u8 = @splat('d');
    long[long.len - 2] = '/';
    const p = supervising.start(pty.slave, pty.slave) orelse {
        _ = std.c.raise(.KILL);
        unreachable;
    };
    var buf: [512]u8 = undefined;
    var err: std.Io.Writer = .fixed(&buf);
    try expectEqual(137, watch(p, tmp.dir, &long, &err));
    try expect(std.mem.endsWith(u8, err.buffered(), "a file it changed and did not save has a journal beside it: open it again and :recover\n"));
}

test "supervising: stopping here stops this process, and once continued continues the editor" {
    // The editor: stopped, then gone once continued.
    const editor = std.c.fork();
    if (editor == 0) {
        _ = std.c.raise(.STOP);
        std.c._exit(7);
    }
    try expect(editor > 0);
    var status: c_int = 0;
    _ = std.c.waitpid(editor, &status, posix.W.UNTRACED);
    try expect(posix.W.IFSTOPPED(@bitCast(status)));
    // The parent, in a process of its own so this one goes on.
    const parent = std.c.fork();
    if (parent == 0) {
        supervising.stopHere(editor);
        std.c._exit(0);
    }
    try expect(parent > 0);
    _ = std.c.waitpid(parent, &status, posix.W.UNTRACED);
    try expect(posix.W.IFSTOPPED(@bitCast(status)));
    // The shell's `fg` continues the parent, which continues the editor.
    _ = std.c.kill(parent, .CONT);
    _ = std.c.waitpid(parent, &status, 0);
    try expectEqual(0, posix.W.EXITSTATUS(@bitCast(status)));
    _ = std.c.waitpid(editor, &status, 0);
    try expect(posix.W.IFEXITED(@bitCast(status)));
    try expectEqual(7, posix.W.EXITSTATUS(@bitCast(status)));
}

test "supervising: an editor whose parent is killed is hung up on, and ends" {
    if (!supervising.follows_parent) return error.SkipZigTest;
    const pty: Pty = try .open();
    defer pty.close();
    // Held open by the editor alone once the parent is gone: its end
    // closes it.
    var fds: [2]posix.fd_t = undefined;
    try expectEqual(0, std.c.pipe(&fds));
    defer _ = std.c.close(fds[0]);
    const parent = std.c.fork();
    if (parent == 0) {
        _ = std.c.close(fds[0]);
        _ = supervising.start(pty.slave, pty.slave) orelse {
            // The editor, waiting for nothing.
            while (true) _ = pause();
        };
        _ = std.c.write(fds[1], "s", 1);
        while (true) _ = pause();
    }
    try expect(parent > 0);
    _ = std.c.close(fds[1]);
    var byte: [1]u8 = undefined;
    try expectEqual(1, std.c.read(fds[0], &byte, 1));
    _ = std.c.kill(parent, .KILL);
    var status: c_int = 0;
    _ = std.c.waitpid(parent, &status, 0);
    var pfd = [_]posix.pollfd{.{ .fd = fds[0], .events = posix.POLL.IN, .revents = 0 }};
    try expectEqual(1, std.c.poll(&pfd, 1, 5000));
    try expectEqual(0, std.c.read(fds[0], &byte, 1));
}

/// Runs `followParent(pid)` in a child of this process, then ends it with
/// 0; returns the child's wait status.
fn followInChild(pid: posix.pid_t) !u32 {
    const editor = std.c.fork();
    if (editor == 0) {
        supervising.followParent(if (pid == 0) std.c.getppid() else pid);
        std.c._exit(0);
    }
    try expect(editor > 0);
    var status: c_int = 0;
    _ = std.c.waitpid(editor, &status, 0);
    return @bitCast(status);
}

test "supervising: an editor whose parent went before it asked is hung up on at once" {
    if (!supervising.follows_parent) return error.SkipZigTest;
    // Not its parent: as if the parent had died and the editor been
    // given another.
    const status = try followInChild(1);
    try expect(posix.W.IFSIGNALED(status));
    try expectEqual(posix.SIG.HUP, posix.W.TERMSIG(status));
}

test "supervising: an editor whose parent lives goes on" {
    const status = try followInChild(0);
    try expect(posix.W.IFEXITED(status));
    try expectEqual(0, posix.W.EXITSTATUS(status));
}
