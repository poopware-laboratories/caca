//! Tests for `journal.zig`, in a temporary directory: the journal file
//! beside a document, its name, appends and their limit, and removal.

const std = @import("std");
const journal = @import("journal.zig");
const jr = @import("../journal.zig");
const Change = @import("../buffer.zig").change.Change;

const gpa = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

fn read(dir: std.Io.Dir, path: []const u8) ![]u8 {
    return dir.readFileAlloc(io, path, gpa, .limited(1 << 20));
}

test "journal: named after its document, hidden, beside it" {
    var buf: [journal.max_name]u8 = undefined;
    try expectEqualStrings(".notes.txt.journal", journal.name(&buf, "notes.txt"));
    // A hidden document keeps its one dot.
    try expectEqualStrings(".bashrc.journal", journal.name(&buf, ".bashrc"));
}

test "journal: a name too long is cut between characters to fit" {
    var buf: [journal.max_name]u8 = undefined;
    var long: [400]u8 = undefined;
    for (0..200) |i| long[2 * i ..][0..2].* = "é".*;
    const n = journal.name(&buf, &long);
    try expect(n.len <= journal.max_name);
    try expect(std.mem.endsWith(u8, n, ".journal"));
    try expect(std.unicode.utf8ValidateSlice(n));
}

test "journal: created with its header, and holding each change set appended" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var j = try journal.Journal.create(io, tmp.dir, "notes.txt", .of("ab\n"), journal.max_journal);
    defer j.close(io);
    try expectEqualStrings(".notes.txt.journal", j.path());
    const sets = [_][]const Change{
        &.{.{ .start = 0, .end = 0, .text = "x" }},
        &.{ .{ .start = 0, .end = 1, .text = "" }, .{ .start = 2, .end = 3, .text = "yz" } },
    };
    for (sets) |set| try j.append(io, set);
    const bytes = try read(tmp.dir, ".notes.txt.journal");
    defer gpa.free(bytes);
    try expect(jr.header.decode(bytes).base.matches("ab\n"));
    var rest = bytes[jr.header.len..];
    for (sets) |set| {
        const got = (try jr.record.decode(gpa, rest)).record;
        defer gpa.free(got.changes);
        try expectEqual(set.len, got.changes.len);
        try expectEqualStrings(set[set.len - 1].text, got.changes[got.changes.len - 1].text);
        rest = rest[got.used..];
    }
    try expectEqual(.end, try jr.record.decode(gpa, rest));
}

test "journal: beside a document in another directory" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDir(io, "sub", .default_dir);
    var j = try journal.Journal.create(io, tmp.dir, "sub/a.zig", .of(""), journal.max_journal);
    defer j.close(io);
    try expectEqualStrings("sub/.a.zig.journal", j.path());
    try tmp.dir.access(io, "sub/.a.zig.journal", .{});
}

test "journal: one left by a crash is never opened or written over" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = ".f.journal", .data = "earlier" });
    try expectError(error.PathAlreadyExists, journal.Journal.create(io, tmp.dir, "f", .of(""), journal.max_journal));
    const bytes = try read(tmp.dir, ".f.journal");
    defer gpa.free(bytes);
    try expectEqualStrings("earlier", bytes);
}

test "journal: only its owner may read it, as the text it holds" {
    if (!std.Io.File.Permissions.has_executable_bit) return error.SkipZigTest;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var j = try journal.Journal.create(io, tmp.dir, "f", .of(""), journal.max_journal);
    defer j.close(io);
    const st = try tmp.dir.statFile(io, ".f.journal", .{});
    try expectEqual(0o600, st.permissions.toMode() & 0o777);
}

test "journal: a change set past the limit is refused whole, and the ones before kept" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const one = [_]Change{.{ .start = 0, .end = 0, .text = "abc" }};
    const room = jr.header.len + jr.record.size(&one);
    var j = try journal.Journal.create(io, tmp.dir, "f", .of(""), room);
    defer j.close(io);
    try j.append(io, &one);
    try expectError(error.Full, j.append(io, &.{.{ .start = 0, .end = 0, .text = "d" }}));
    const bytes = try read(tmp.dir, ".f.journal");
    defer gpa.free(bytes);
    try expectEqual(room, bytes.len);
    // Full stays full: nothing after a refused change set would replay.
    try expectError(error.Full, j.append(io, &.{}));
}

test "journal: a limit smaller than the header refuses to start" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try expectError(error.Full, journal.Journal.create(io, tmp.dir, "f", .of(""), jr.header.len - 1));
    // And leaves no file behind.
    try expectError(error.FileNotFound, tmp.dir.access(io, ".f.journal", .{}));
}

test "journal: removed, it is gone; closed, it stays for a replay" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var gone = try journal.Journal.create(io, tmp.dir, "a", .of(""), journal.max_journal);
    try gone.remove(io, tmp.dir);
    try expectError(error.FileNotFound, tmp.dir.access(io, ".a.journal", .{}));
    var kept = try journal.Journal.create(io, tmp.dir, "b", .of(""), journal.max_journal);
    kept.close(io);
    try tmp.dir.access(io, ".b.journal", .{});
    // Once removed, a new one may start under the same name.
    var again = try journal.Journal.create(io, tmp.dir, "a", .of(""), journal.max_journal);
    again.close(io);
}

test "journal: a directory that cannot be written has no journal, and says why" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try expectError(error.FileNotFound, journal.Journal.create(io, tmp.dir, "missing/f", .of(""), journal.max_journal));
}
