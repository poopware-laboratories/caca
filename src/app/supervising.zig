//! The parent that runs the editor as its child, so a death the editor
//! cannot catch (SIGKILL, a crash past its panic handler) still leaves the
//! terminal as it was and says where the changes are (`supervise.zig`
//! decides what each end means). The parent forks before the terminal is
//! touched, keeps its settings, and waits: an exit passes through, a stop
//! is followed so the shell sees the job stop, and the end and stop
//! signals sent to it go on to the editor. Shell code: it forks and
//! signals.

const std = @import("std");
const fs = @import("../fs.zig");
const term = @import("../term.zig");
const supervise = @import("supervise.zig");

const posix = std.posix;
const builtin = @import("builtin");

/// Whether the editor is hung up on when its parent dies (`start`):
/// Linux asks for it (`PR_SET_PDEATHSIG`); elsewhere it is a TODO.md item.
pub const follows_parent = builtin.target.os.tag == .linux;

pub const Parent = struct {
    child: posix.pid_t,
    in: posix.fd_t,
    out: posix.fd_t,
    /// The terminal's settings before the editor ran.
    settings: term.attr.Termios,

    /// Waits for the editor to end and returns the code to exit with.
    /// `stop` stops this process while the editor is stopped, then
    /// continues the editor (`stopHere`). On a death by a signal the
    /// terminal is put back and the journal beside `path` (in `dir`)
    /// named on `err`. The signals sent here stop going to the editor once
    /// it is over.
    pub fn watch(self: Parent, io: std.Io, dir: std.Io.Dir, path: ?[]const u8, err: *std.Io.Writer, stop: *const fn (posix.pid_t) void) u8 {
        defer forward(false);
        while (true) {
            var status: c_int = 0;
            const r = std.c.waitpid(self.child, &status, posix.W.UNTRACED);
            if (r < 0) {
                if (posix.errno(r) == .INTR) continue;
                // No editor left to wait for: nothing more is known.
                return 1;
            }
            const o = supervise.outcome(@bitCast(status));
            switch (o) {
                .exited => return supervise.exitCode(o),
                .stopped => stop(self.child),
                .killed => |sig| {
                    term.tty.putBack(self.in, self.out, self.settings);
                    var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
                    // A message that cannot be written is lost with the
                    // terminal; the exit code still says it.
                    supervise.say(err, sig, path, journalOf(io, dir, path, &buf)) catch {};
                    return supervise.exitCode(o);
                },
            }
        }
    }
};

/// Forks when `in` is a terminal: returns the parent's side in the
/// parent, null in the editor's (the child), and null when there is no
/// terminal or no fork, where the editor runs unsupervised.
pub fn start(in: posix.fd_t, out: posix.fd_t) ?Parent {
    const settings = term.attr.get(in) catch return null;
    const parent = std.c.getpid();
    const pid = std.c.fork();
    if (pid == 0) followParent(parent);
    if (pid <= 0) return null;
    child.store(pid, .release);
    forward(true);
    return .{ .child = pid, .in = in, .out = out, .settings = settings };
}

/// Stops this process as the editor `pid` did, so the shell sees its job
/// stop, and once continued continues the editor too.
pub fn stopHere(pid: posix.pid_t) void {
    _ = std.c.raise(.STOP);
    _ = std.c.kill(pid, .CONT);
}

/// In the editor: a hang-up once the parent `pid` dies, so a killed parent
/// does not leave it running beside the shell's prompt; it writes its
/// recovery files and ends, as when the terminal goes. A parent already
/// gone before the request is a hang-up now.
pub fn followParent(pid: posix.pid_t) void {
    if (!follows_parent) return;
    _ = std.c.prctl(@backingInt(std.os.linux.PR.SET_PDEATHSIG), @as(c_int, @backingInt(posix.SIG.HUP)));
    if (std.c.getppid() != pid) _ = std.c.raise(.HUP);
}

var child: std.atomic.Value(posix.pid_t) = .init(0);

fn onSignal(sig: posix.SIG) callconv(.c) void {
    _ = std.c.kill(child.load(.acquire), sig);
}

/// The signals that would end or stop this process, sent on to the editor
/// instead (`on`), or this process's own again.
fn forward(on: bool) void {
    const act: posix.Sigaction = .{
        .handler = .{ .handler = if (on) onSignal else posix.SIG.DFL },
        .mask = posix.sigemptyset(),
        .flags = posix.SA.RESTART,
    };
    for ([_]posix.SIG{ .HUP, .INT, .QUIT, .TERM, .TSTP }) |sig| posix.sigaction(sig, &act, null);
}

/// The journal beside `path`, when there is one.
fn journalOf(io: std.Io, dir: std.Io.Dir, path: ?[]const u8, buf: *[std.Io.Dir.max_path_bytes]u8) ?[]const u8 {
    const where = fs.journal.pathOf(buf, path orelse return null) catch return null;
    dir.access(io, where, .{}) catch return null;
    return where;
}
