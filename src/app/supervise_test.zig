//! Tests for `supervise.zig`: what the parent does once the editor it
//! runs has exited, died by a signal or stopped.

const std = @import("std");
const supervise = @import("supervise.zig");

const SIG = std.posix.SIG;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

// Wait statuses as POSIX systems encode them (`<sys/wait.h>`): the exit
// code above the low byte; a signal's number in the low seven bits; a
// stop as 0x7f with the signal above it.
fn exited(code: u8) u32 {
    return @as(u32, code) << 8;
}
fn signaled(sig: SIG) u32 {
    return @intCast(@backingInt(sig));
}
fn stopped(sig: SIG) u32 {
    return @as(u32, @intCast(@backingInt(sig))) << 8 | 0x7f;
}

test "supervise: an exit passes its code through" {
    try expectEqual(supervise.Outcome{ .exited = 0 }, supervise.outcome(exited(0)));
    try expectEqual(supervise.Outcome{ .exited = 1 }, supervise.outcome(exited(1)));
    try expectEqual(supervise.Outcome{ .exited = 255 }, supervise.outcome(exited(255)));
}

test "supervise: a death by a signal is said, with the shell's code for it" {
    const kill = supervise.outcome(signaled(.KILL));
    try expectEqual(supervise.Outcome{ .killed = .KILL }, kill);
    try expectEqual(137, supervise.exitCode(kill));
    try expectEqual(139, supervise.exitCode(supervise.outcome(signaled(.SEGV))));
    try expectEqual(134, supervise.exitCode(supervise.outcome(signaled(.ABRT))));
    try expectEqual(42, supervise.exitCode(supervise.outcome(exited(42))));
}

test "supervise: a stop is one to follow, whatever stopped it" {
    try expectEqual(supervise.Outcome.stopped, supervise.outcome(stopped(.TSTP)));
    try expectEqual(supervise.Outcome.stopped, supervise.outcome(stopped(.STOP)));
    try expectEqual(supervise.Outcome.stopped, supervise.outcome(stopped(.TTIN)));
}

fn expectSaid(want: []const u8, sig: SIG, path: ?[]const u8, journal: ?[]const u8) !void {
    var buf: [512]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try supervise.say(&w, sig, path, journal);
    try expectEqualStrings(want, w.buffered());
}

test "supervise: a death names the journal of the file it was editing" {
    try expectSaid(
        "caca: the editor was killed by signal 9 (KILL); its unsaved changes are in \".notes.txt.journal\": open \"notes.txt\" again and :recover\n",
        .KILL,
        "notes.txt",
        ".notes.txt.journal",
    );
    try expectSaid(
        "caca: the editor was killed by signal 11 (SEGV); its unsaved changes are in \"sub/.f.journal\": open \"sub/f\" again and :recover\n",
        .SEGV,
        "sub/f",
        "sub/.f.journal",
    );
}

test "supervise: without a journal beside its file, any other file's is pointed to" {
    const other = "caca: the editor was killed by signal 9 (KILL); a file it changed and did not save has a journal beside it: open it again and :recover\n";
    // Its own file had no changes, or none was named.
    try expectSaid(other, .KILL, "notes.txt", null);
    try expectSaid(other, .KILL, null, null);
}

test "supervise: names from outside are written as the screen would show them" {
    try expectSaid(
        "caca: the editor was killed by signal 9 (KILL); its unsaved changes are in \".^[[2J.journal\": open \"^[[2J\" again and :recover\n",
        .KILL,
        "\x1b[2J",
        ".\x1b[2J.journal",
    );
}

test "supervise: a signal without a name is said by its number" {
    var buf: [512]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try supervise.say(&w, @fromBackingInt(77), null, null);
    try expect(std.mem.startsWith(u8, w.buffered(), "caca: the editor was killed by signal 77; "));
}

test "supervise: a death that dumped core is the same signal" {
    // The core dump flag (0x80) sits beside the signal's number.
    const o = supervise.outcome(signaled(.SEGV) | 0x80);
    try expectEqual(supervise.Outcome{ .killed = .SEGV }, o);
    try expectEqual(139, supervise.exitCode(o));
    try expectEqual(134, supervise.exitCode(supervise.outcome(signaled(.ABRT) | 0x80)));
}

test "supervise: a signal without a name still gives the shell's code" {
    try expectEqual(128 + 40, supervise.exitCode(.{ .killed = @fromBackingInt(40) }));
    try expectEqual(128 + 64, supervise.exitCode(.{ .killed = @fromBackingInt(64) }));
}

test "supervise: a message that does not fit fails as its writer does" {
    var buf: [16]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try std.testing.expectError(error.WriteFailed, supervise.say(&w, .KILL, "f", ".f.journal"));
    var nothing: std.Io.Writer = .fixed(&.{});
    try std.testing.expectError(error.WriteFailed, supervise.say(&nothing, .KILL, null, null));
}
