//! Tests for finding and reading the journal a document's earlier
//! session left (`journal.zig`: `pathOf`, `read`).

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

test "journal read: the path of a document's journal is beside it" {
    var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    try expectEqualStrings(".notes.txt.journal", try journal.pathOf(&buf, "notes.txt"));
    try expectEqualStrings("sub/dir/.a.zig.journal", try journal.pathOf(&buf, "sub/dir/a.zig"));
    try expectEqualStrings("/etc/.hosts.journal", try journal.pathOf(&buf, "/etc/hosts"));
    try expectEqualStrings("./.bashrc.journal", try journal.pathOf(&buf, "./.bashrc"));
}

test "journal read: a path with no room left for the journal's name is too long" {
    var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    var long: [std.Io.Dir.max_path_bytes]u8 = @splat('d');
    long[long.len - 2] = '/';
    try expectError(error.NameTooLong, journal.pathOf(&buf, &long));
}

test "journal read: none beside a document is null" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try expectEqual(null, try journal.read(io, gpa, tmp.dir, "f", journal.max_journal));
    // Nor in a directory that does not exist.
    try expectEqual(null, try journal.read(io, gpa, tmp.dir, "gone/f", journal.max_journal));
}

test "journal read: gives back the bytes a journal was written with" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "sub");
    var j = try journal.Journal.create(io, tmp.dir, "sub/f", .of("abc\n"), journal.max_journal);
    const one = [_]Change{.{ .start = 0, .end = 0, .text = "x" }};
    try j.append(io, &one);
    j.close(io);
    const bytes = (try journal.read(io, gpa, tmp.dir, "sub/f", journal.max_journal)).?;
    defer gpa.free(bytes);
    try expectEqual(jr.header.len + jr.record.size(&one), bytes.len);
    const got = try jr.replay.replay(gpa, bytes, "abc\n", 1 << 20);
    defer gpa.free(got.replayed.text);
    try expectEqualStrings("xabc\n", got.replayed.text);
}

test "journal read: one larger than the limit is refused, one at it is read" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = ".f.journal", .data = "0123456789" });
    try expectError(error.FileTooBig, journal.read(io, gpa, tmp.dir, "f", 9));
    const bytes = (try journal.read(io, gpa, tmp.dir, "f", 10)).?;
    defer gpa.free(bytes);
    try expectEqualStrings("0123456789", bytes);
}

test "journal read: a directory in the journal's place is not read" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, ".f.journal");
    try expect(std.meta.isError(journal.read(io, gpa, tmp.dir, "f", journal.max_journal)));
}
