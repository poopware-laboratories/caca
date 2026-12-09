//! Tests that a recovery file is whole or absent: its text is written
//! under a temporary name and only then given a recovery name, so a
//! process ended partway, or a write that fails, never leaves a cut-off
//! `.recovered` that looks complete.

const std = @import("std");
const recovery = @import("recovery.zig");

const posix = std.posix;
const io = std.testing.io;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The names in `dir`, sorted, joined by spaces, in `buf`.
fn names(dir: std.Io.Dir, buf: []u8) ![]const u8 {
    var all: [8][]const u8 = undefined;
    var name_buf: [512]u8 = undefined;
    var used: usize = 0;
    var n: usize = 0;
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        @memcpy(name_buf[used..][0..entry.name.len], entry.name);
        all[n] = name_buf[used..][0..entry.name.len];
        used += entry.name.len;
        n += 1;
    }
    std.mem.sort([]const u8, all[0..n], {}, struct {
        fn less(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.less);
    var w: std.Io.Writer = .fixed(buf);
    for (all[0..n], 0..) |name, i| try w.print("{s}{s}", .{ if (i > 0) " " else "", name });
    return w.buffered();
}

test "recovery whole: a recovery leaves its file and nothing else" {
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "saved\n" });
    var buf: [recovery.max_name]u8 = undefined;
    try expectEqualStrings("f.recovered", try recovery.write(io, tmp.dir, "f", "unsaved\n", &buf));
    var list: [256]u8 = undefined;
    try expectEqualStrings("f f.recovered", try names(tmp.dir, &list));
}

test "recovery whole: a write that fails partway leaves no recovery file" {
    if (!std.Io.File.Permissions.has_executable_bit) return error.SkipZigTest;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "saved\n" });
    // A file size limit cuts the write short, as a full disk would; its
    // signal ignored, as the editor ignores it, so the write fails instead.
    const ignore: posix.Sigaction = .{ .handler = .{ .handler = posix.SIG.IGN }, .mask = posix.sigemptyset(), .flags = 0 };
    var old_action: posix.Sigaction = undefined;
    posix.sigaction(posix.SIG.XFSZ, &ignore, &old_action);
    defer posix.sigaction(posix.SIG.XFSZ, &old_action, null);
    const limit = try posix.getrlimit(.FSIZE);
    try posix.setrlimit(.FSIZE, .{ .cur = 4096, .max = limit.max });
    var buf: [recovery.max_name]u8 = undefined;
    const written = recovery.write(io, tmp.dir, "f", &@as([8192]u8, @splat('x')), &buf);
    try posix.setrlimit(.FSIZE, limit);
    try std.testing.expectError(error.FileTooBig, written);
    // No cut-off recovery file, and no temporary file left behind.
    var list: [256]u8 = undefined;
    try expectEqualStrings("f", try names(tmp.dir, &list));
}

test "recovery whole: an earlier recovery file is never replaced, and no temporary is left" {
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f.recovered", .data = "first\n" });
    var buf: [recovery.max_name]u8 = undefined;
    try expectEqualStrings("f.recovered.1", try recovery.write(io, tmp.dir, "f", "second\n", &buf));
    var text: [16]u8 = undefined;
    try expectEqualStrings("first\n", try tmp.dir.readFile(io, "f.recovered", &text));
    try expectEqualStrings("second\n", try tmp.dir.readFile(io, "f.recovered.1", &text));
    var list: [256]u8 = undefined;
    try expectEqualStrings("f.recovered f.recovered.1", try names(tmp.dir, &list));
}

test "recovery whole: with every name taken, the one file added is the whole text" {
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    var buf: [recovery.max_name]u8 = undefined;
    for (0..recovery.max_tries) |i| {
        try tmp.dir.writeFile(io, .{ .sub_path = try recovery.name(&buf, "f", i), .data = "" });
    }
    const where = try recovery.write(io, tmp.dir, "f", "x\n", &buf);
    var count: usize = 0;
    var it = tmp.dir.iterate();
    while (try it.next(io)) |entry| {
        if (!std.mem.eql(u8, entry.name, where)) try expect(std.mem.startsWith(u8, entry.name, "f.recovered"));
        count += 1;
    }
    try expectEqual(recovery.max_tries + 1, count);
    // Taken names keep what they held.
    var text: [16]u8 = undefined;
    try expectEqualStrings("", try tmp.dir.readFile(io, "f.recovered", &text));
}

test "recovery whole: the recovery file is readable by its owner only" {
    if (!std.Io.File.Permissions.has_executable_bit) return error.SkipZigTest;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [recovery.max_name]u8 = undefined;
    const where = try recovery.write(io, tmp.dir, "f", "secret\n", &buf);
    const st = try tmp.dir.statFile(io, where, .{});
    try expectEqual(0o600, st.permissions.toMode() & 0o777);
}
