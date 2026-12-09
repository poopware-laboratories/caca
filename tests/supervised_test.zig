//! The binary as a shell runs it, on a pseudo-terminal: the editor under
//! its supervising parent (`app/supervising.zig`), each a process of its
//! own, which `terminal_test.zig`, running the editor in a thread, cannot
//! be. The test plays the shell and the terminal emulator, and kills the
//! editor as nothing it can catch would.

const std = @import("std");
const builtin = @import("builtin");
const caca = @import("caca");
const binary = @import("binary");

const posix = std.posix;
const io = std.testing.io;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

extern "c" fn posix_openpt(flags: c_int) c_int;
extern "c" fn grantpt(fd: c_int) c_int;
extern "c" fn unlockpt(fd: c_int) c_int;
extern "c" fn ptsname(fd: c_int) ?[*:0]const u8;

/// The binary under test, as `execve` takes it.
const caca_path: [:0]const u8 = std.fmt.comptimePrint("{s}", .{binary.caca});

/// TIOCSWINSZ.
const set_winsize: u32 = @truncate(posix.T.IOCSWINSZ);

/// The binary started on a fresh pseudo-terminal, in a directory of its
/// own, editing `f.txt`.
const Shell = struct {
    master: posix.fd_t,
    /// The terminal's side, kept open to read its settings.
    slave: posix.fd_t,
    tmp: std.testing.TmpDir,
    /// The process the shell started: the supervising parent; 0 once it
    /// has been waited for.
    pid: posix.pid_t,
    /// Everything written to the terminal, in order.
    seen: std.ArrayList(u8) = .empty,

    fn start(self: *Shell, text: []const u8) !void {
        const flags: posix.O = .{ .ACCMODE = .RDWR, .NOCTTY = true };
        const master = posix_openpt(@bitCast(@as(u32, @bitCast(flags))));
        if (master < 0) return error.SkipZigTest;
        errdefer _ = std.c.close(master);
        if (grantpt(master) != 0 or unlockpt(master) != 0) return error.SkipZigTest;
        const name = ptsname(master) orelse return error.SkipZigTest;
        const slave = try posix.openatZ(posix.AT.FDCWD, name, flags, 0);
        errdefer _ = std.c.close(slave);
        const ws: posix.winsize = .{ .row = 10, .col = 60, .xpixel = 0, .ypixel = 0 };
        _ = std.c.ioctl(master, @as(c_int, @bitCast(set_winsize)), &ws);
        var tmp = std.testing.tmpDir(.{});
        errdefer tmp.cleanup();
        try tmp.dir.writeFile(io, .{ .sub_path = "f.txt", .data = text });
        // Everything the child needs is made before the fork: it may only
        // make system calls until it runs the binary.
        var exe_buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
        // Absolute: the child changes directory before it runs it.
        const exe = std.c.realpath(caca_path, &exe_buf) orelse return error.SkipZigTest;
        const argv = [_:null]?[*:0]const u8{ exe, "f.txt" };
        const envp = [_:null]?[*:0]const u8{"TERM=xterm-256color"};
        // Closed by a successful exec; a byte on it says the exec failed.
        var exec_pipe: [2]posix.fd_t = undefined;
        if (std.c.pipe2(&exec_pipe, .{ .CLOEXEC = true }) != 0) return error.PipeFailed;
        defer _ = std.c.close(exec_pipe[0]);
        const pid = std.c.fork();
        if (pid < 0) {
            _ = std.c.close(exec_pipe[1]);
            return error.ForkFailed;
        }
        if (pid == 0) {
            for (0..3) |fd| _ = std.c.dup2(slave, @intCast(fd));
            _ = std.c.close(master);
            if (std.c.fchdir(tmp.dir.handle) == 0) _ = std.c.execve(exe, &argv, &envp);
            _ = std.c.write(exec_pipe[1], "x", 1);
            std.c._exit(127);
        }
        _ = std.c.close(exec_pipe[1]);
        var byte: [1]u8 = undefined;
        if (std.c.read(exec_pipe[0], &byte, 1) != 0) {
            // Not runnable here: built for a target this host runs only
            // through an emulator (the qemu CI job).
            _ = std.c.waitpid(pid, null, 0);
            return error.SkipZigTest;
        }
        self.* = .{ .master = master, .slave = slave, .tmp = tmp, .pid = pid };
    }

    fn close(self: *Shell) void {
        // Never -1 here: that would signal every process there is.
        if (self.pid > 0) {
            _ = std.c.kill(self.pid, .KILL);
            _ = std.c.waitpid(self.pid, null, 0);
        }
        self.seen.deinit(std.testing.allocator);
        self.tmp.cleanup();
        _ = std.c.close(self.slave);
        _ = std.c.close(self.master);
    }

    /// Reads what was written until it has been quiet for `quiet_ms`.
    fn drain(self: *Shell, quiet_ms: i32) !void {
        var buf: [4096]u8 = undefined;
        while (true) {
            var fds = [_]posix.pollfd{.{ .fd = self.master, .events = posix.POLL.IN, .revents = 0 }};
            if (try posix.poll(&fds, quiet_ms) == 0) return;
            const n = posix.read(self.master, &buf) catch return;
            if (n == 0) return;
            try self.seen.appendSlice(std.testing.allocator, buf[0..n]);
        }
    }

    /// Reads until `needle` has been written from `from` on, failing after
    /// 10 seconds.
    fn waitFor(self: *Shell, from: usize, needle: []const u8) !void {
        const deadline = std.Io.Clock.awake.now(io).addDuration(.fromSeconds(10));
        while (std.mem.indexOf(u8, self.seen.items[from..], needle) == null) {
            if (std.Io.Clock.awake.now(io).compare(.gte, deadline)) return error.Timeout;
            try self.drain(20);
        }
    }

    /// Waits until `name` is in the editor's directory, failing after 10
    /// seconds.
    fn waitForFile(self: *Shell, name: []const u8) !void {
        const deadline = std.Io.Clock.awake.now(io).addDuration(.fromSeconds(10));
        while (true) {
            if (self.tmp.dir.access(io, name, .{})) |_| return else |_| {}
            if (std.Io.Clock.awake.now(io).compare(.gte, deadline)) return error.Timeout;
            try self.drain(20);
        }
    }

    /// The editor: the supervising parent's one child (Linux, proc(5)).
    fn editor(self: *Shell) !posix.pid_t {
        var path: [64]u8 = undefined;
        const name = try std.fmt.bufPrint(&path, "/proc/{d}/task/{d}/children", .{ self.pid, self.pid });
        var buf: [64]u8 = undefined;
        const list = try std.Io.Dir.cwd().readFile(io, name, &buf);
        const first = std.mem.trim(u8, list, " \n");
        const pid = try std.fmt.parseInt(posix.pid_t, first, 10);
        // 0 or less would signal whole process groups.
        if (pid <= 1) return error.NoEditor;
        return pid;
    }

    /// Waits for the supervising parent to end, reading all the while so
    /// its last writes never block; its wait status.
    fn wait(self: *Shell) !u32 {
        const deadline = std.Io.Clock.awake.now(io).addDuration(.fromSeconds(10));
        while (true) {
            var status: c_int = 0;
            const r = std.c.waitpid(self.pid, &status, posix.W.NOHANG);
            if (r == self.pid) {
                try self.drain(20);
                self.pid = 0;
                return @bitCast(status);
            }
            if (std.Io.Clock.awake.now(io).compare(.gte, deadline)) return error.Timeout;
            try self.drain(20);
        }
    }
};

test "supervised: the editor killed in insert mode leaves a cooked terminal, the journal named and code 137" {
    // The editor's pid is read from /proc; the binary must run here.
    if (builtin.target.os.tag != .linux) return error.SkipZigTest;
    var sh: Shell = undefined;
    try sh.start("hello\n");
    defer sh.close();
    const before = try caca.term.attr.get(sh.slave);
    try sh.waitFor(0, "f.txt");
    try sh.waitFor(0, "NORMAL");
    _ = std.c.write(sh.master, "iXY", 3);
    try sh.waitFor(0, "INSERT");
    // Its first change starts the journal.
    try sh.waitForFile(".f.txt.journal");
    const raw = try caca.term.attr.get(sh.slave);
    try expect(!std.meta.eql(before, raw));
    try expectEqual(0, std.c.kill(try sh.editor(), .KILL));
    const status = try sh.wait();
    try expect(posix.W.IFEXITED(status));
    try expectEqual(137, posix.W.EXITSTATUS(status));
    try expect(std.meta.eql(before, try caca.term.attr.get(sh.slave)));
    const said = sh.seen.items;
    const leave = std.mem.lastIndexOf(u8, said, caca.term.modes.leave) orelse return error.TestUnexpectedResult;
    const message = "caca: the editor was killed by signal 9 (KILL); its unsaved changes are in \".f.txt.journal\": open \"f.txt\" again and :recover";
    const at = std.mem.indexOf(u8, said, message) orelse return error.TestUnexpectedResult;
    // The terminal is put back before the message is written to it.
    try expect(leave < at);
}
