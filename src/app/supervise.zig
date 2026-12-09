//! What the supervising parent does once the editor it runs as its child
//! changes state (`waitpid`): an exit passes its code through; a death by
//! a signal the editor could not catch (SIGKILL, or a crash past its
//! panic handler) is said, naming the journal its changes are in, with
//! the code a shell gives it (128 plus the signal); a stop is followed,
//! so the shell sees the job stop. Pure: the parent's process work lives
//! with the terminal's.

const std = @import("std");
const visible = @import("../unicode.zig").visible;

const SIG = std.posix.SIG;
const W = std.posix.W;

pub const Outcome = union(enum) {
    exited: u8,
    killed: SIG,
    stopped,
};

/// What a wait status from `waitpid` (with `WUNTRACED`) says happened.
pub fn outcome(status: u32) Outcome {
    if (W.IFEXITED(status)) return .{ .exited = W.EXITSTATUS(status) };
    if (W.IFSIGNALED(status)) return .{ .killed = W.TERMSIG(status) };
    return .stopped;
}

/// The code the parent exits with once the editor is over.
pub fn exitCode(o: Outcome) u8 {
    return switch (o) {
        .exited => |code| code,
        .killed => |sig| 128 +| @as(u8, @truncate(@backingInt(sig))),
        .stopped => unreachable,
    };
}

/// Says that the editor died by `sig`. `journal` is the journal beside
/// `path`, the file it was started on, when there is one; otherwise the
/// journal of whichever file it changed is pointed to.
pub fn say(w: *std.Io.Writer, sig: SIG, path: ?[]const u8, journal: ?[]const u8) std.Io.Writer.Error!void {
    try w.print("caca: the editor was killed by signal {d}", .{@backingInt(sig)});
    if (std.enums.tagName(SIG, sig)) |name| try w.print(" ({s})", .{name});
    if (journal) |j| {
        try w.print("; its unsaved changes are in \"{f}\": open \"{f}\" again and :recover\n", .{ visible.of(j), visible.of(path.?) });
    } else {
        try w.writeAll("; a file it changed and did not save has a journal beside it: open it again and :recover\n");
    }
}
