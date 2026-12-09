//! Tests for the crash journal a session keeps beside each file it edits
//! (`journaling.zig`): created on the first change, appended to on every
//! change set, started again on a save, removed on a clean quit or a
//! close, and kept when the session ends any other way.

const std = @import("std");
const Session = @import("session.zig").Session;
const jr = @import("../journal.zig");
const buffer = @import("../buffer.zig");

const io = std.testing.io;
const gpa = std.testing.allocator;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

/// Types `keys` one byte per read.
fn feedKeys(s: *Session, keys: []const u8) !void {
    for (keys) |*b| {
        try s.feed(b[0..1]);
        try s.timeout();
    }
}

fn exists(dir: std.Io.Dir, path: []const u8) bool {
    dir.access(io, path, .{}) catch return false;
    return true;
}

/// Checks that the journal at `path` starts from `base` and that its
/// records, replayed on `base`, give `want`.
fn expectJournal(dir: std.Io.Dir, path: []const u8, base: []const u8, want: []const u8) !void {
    const bytes = try dir.readFileAlloc(io, path, gpa, .limited(1 << 20));
    defer gpa.free(bytes);
    try expect(jr.header.decode(bytes).base.matches(base));
    var b: buffer.Buffer = try .init(gpa, base);
    defer b.deinit();
    var rest = bytes[jr.header.len..];
    while (true) switch (try jr.record.decode(gpa, rest)) {
        .end => break,
        .torn => return error.TestUnexpectedResult,
        .record => |r| {
            defer gpa.free(r.changes);
            try b.apply(r.changes);
            rest = rest[r.used..];
        },
    };
    try expectEqualStrings(want, b.bytes());
}

test "session journal: none until the first change, then every change set" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 20, 5);
    defer s.deinit();
    try feedKeys(&s, "l");
    try expect(!exists(tmp.dir, ".f.journal"));
    try feedKeys(&s, "ix\x1b");
    try expectJournal(tmp.dir, ".f.journal", "abc\n", "axbc\n");
    // Undo and redo are change sets too.
    try feedKeys(&s, "u");
    try expectJournal(tmp.dir, ".f.journal", "abc\n", "abc\n");
    try feedKeys(&s, "Ud");
    try expectJournal(tmp.dir, ".f.journal", "abc\n", s.ed.doc.text());
}

test "session journal: a save removes it, and the next change starts one from the saved text" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 20, 5);
    defer s.deinit();
    try feedKeys(&s, "ix\x1b:w\r");
    s.settle();
    try expect(!s.ed.doc.isModified());
    try expect(!exists(tmp.dir, ".f.journal"));
    try feedKeys(&s, "iy\x1b");
    try expectJournal(tmp.dir, ".f.journal", "xabc\n", "xyabc\n");
}

test "session journal: changes made while a save is written start the next one" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 20, 5);
    defer s.deinit();
    s.start_worker = @import("worker.zig").later;
    try feedKeys(&s, "ix\x1b:w\r");
    try feedKeys(&s, "iy\x1b");
    // The old journal still has every change until the save is in.
    try expectJournal(tmp.dir, ".f.journal", "abc\n", "xyabc\n");
    s.saving.?.runNow();
    try s.collect();
    try expect(s.ed.doc.isModified());
    try expectJournal(tmp.dir, ".f.journal", "xabc\n", "xyabc\n");
    try feedKeys(&s, "iz\x1b");
    try expectJournal(tmp.dir, ".f.journal", "xabc\n", "xyzabc\n");
}

test "session journal: a failed save keeps it whole" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 30, 5);
    defer s.deinit();
    try feedKeys(&s, "ix\x1b");
    // Changed on disk since read: the save is refused.
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "other text\n" });
    try feedKeys(&s, ":w\r");
    s.settle();
    try expect(s.ed.doc.isModified());
    try feedKeys(&s, "iy\x1b");
    try expectJournal(tmp.dir, ".f.journal", "abc\n", "xyabc\n");
}

test "session journal: a clean quit removes it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 20, 5);
    try feedKeys(&s, "ix\x1b:q!\r");
    try expect(s.done());
    try expect(exists(tmp.dir, ".f.journal"));
    s.deinit();
    try expect(!exists(tmp.dir, ".f.journal"));
}

test "session journal: kept when the session ends without quitting" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 20, 5);
    try feedKeys(&s, "ix\x1b");
    // The terminal went away: the journal outlives the session.
    s.deinit();
    try expectJournal(tmp.dir, ".f.journal", "abc\n", "xabc\n");
}

test "session journal: :wq leaves none behind" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 20, 5);
    try feedKeys(&s, "ix\x1b:wq\r");
    s.settle();
    try expect(s.done());
    s.deinit();
    try expect(!exists(tmp.dir, ".f.journal"));
}

test "session journal: closing a buffer removes its journal and keeps the others'" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "a", .data = "aa\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "b", .data = "bb\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "a", 30, 5);
    defer s.deinit();
    try feedKeys(&s, "ix\x1b:e b\r");
    s.settle();
    try s.collect();
    try expectEqualStrings("bb\n", s.ed.doc.text());
    try feedKeys(&s, "iy\x1b");
    try expectJournal(tmp.dir, ".a.journal", "aa\n", "xaa\n");
    try expectJournal(tmp.dir, ".b.journal", "bb\n", "ybb\n");
    try feedKeys(&s, ":bd!\r");
    try expect(!exists(tmp.dir, ".b.journal"));
    try expectJournal(tmp.dir, ".a.journal", "aa\n", "xaa\n");
    // Back on `a`, its changes still go to its journal.
    try feedKeys(&s, "iz\x1b");
    try expectJournal(tmp.dir, ".a.journal", "aa\n", "xzaa\n");
}

test "session journal: reloading the file with :e! starts again from what is read" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 30, 5);
    defer s.deinit();
    try feedKeys(&s, "ix\x1b:e!\r");
    s.settle();
    try s.collect();
    try expectEqualStrings("abc\n", s.ed.doc.text());
    try expect(!exists(tmp.dir, ".f.journal"));
    try feedKeys(&s, "iy\x1b");
    try expectJournal(tmp.dir, ".f.journal", "abc\n", "yabc\n");
}

test "session journal: none for a buffer without a file" {
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    var s: Session = try .init(gpa, io, tmp.dir, null, 20, 5);
    defer s.deinit();
    try feedKeys(&s, "ix\x1b");
    var it = tmp.dir.iterate();
    try expectEqual(null, try it.next(io));
}

test "session journal: a journal that appeared since opening is never touched; said once, editing goes on" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 80, 5);
    defer s.deinit();
    // Another session's, written after this one opened the file.
    try tmp.dir.writeFile(io, .{ .sub_path = ".f.journal", .data = "left by a crash" });
    try feedKeys(&s, "ix");
    try expectEqualStrings("xabc\n", s.ed.doc.text());
    try expectEqualStrings("cannot journal \"f\": the file already exists; editing goes on", s.ed.message.text());
    try feedKeys(&s, "y");
    try expectEqualStrings("xyabc\n", s.ed.doc.text());
    try expectEqualStrings("", s.ed.message.text());
    var buf: [32]u8 = undefined;
    try expectEqualStrings("left by a crash", try tmp.dir.readFile(io, ".f.journal", &buf));
}

test "session journal: a full journal is said once and editing goes on" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 80, 5);
    defer s.deinit();
    // Room for the header and one record of one change of one byte.
    const one = [_]buffer.Change{.{ .start = 0, .end = 0, .text = "x" }};
    s.journals.limit = jr.header.len + jr.record.size(&one);
    try feedKeys(&s, "ix");
    try expectEqualStrings("", s.ed.message.text());
    try feedKeys(&s, "y");
    try expectEqualStrings("cannot journal \"f\": the journal is full; editing goes on", s.ed.message.text());
    try feedKeys(&s, "z");
    try expectEqualStrings("xyzabc\n", s.ed.doc.text());
    try expectEqualStrings("", s.ed.message.text());
    // What it holds still replays, to the text as it was when it filled.
    try expectJournal(tmp.dir, ".f.journal", "abc\n", "xabc\n");
}

test "session journal: a save starts a full journal again" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 80, 5);
    defer s.deinit();
    const one = [_]buffer.Change{.{ .start = 0, .end = 0, .text = "x" }};
    s.journals.limit = jr.header.len + jr.record.size(&one);
    try feedKeys(&s, "ix\x1biy\x1b:w\r");
    s.settle();
    try feedKeys(&s, "iz");
    try expectEqualStrings("", s.ed.message.text());
    try expectJournal(tmp.dir, ".f.journal", "xyabc\n", "xyzabc\n");
    // And it is said again when this one fills.
    try feedKeys(&s, "w");
    try expectEqualStrings("cannot journal \"f\": the journal is full; editing goes on", s.ed.message.text());
}

test "session journal: out of memory keeping a set stops it, said once" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 80, 5);
    defer s.deinit();
    try feedKeys(&s, "ix\x1b");
    // As if a set could not be copied.
    s.ed.doc.applied.?.lost = true;
    try feedKeys(&s, "i");
    try expectEqualStrings("cannot journal \"f\": out of memory; editing goes on", s.ed.message.text());
    try feedKeys(&s, "yz");
    try expectEqualStrings("xyzabc\n", s.ed.doc.text());
    try expectEqualStrings("", s.ed.message.text());
    try expectJournal(tmp.dir, ".f.journal", "abc\n", "xabc\n");
}

test "session journal: a file in a directory gets its journal beside it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "sub");
    try tmp.dir.writeFile(io, .{ .sub_path = "sub/f.zig", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "sub/f.zig", 20, 5);
    defer s.deinit();
    try feedKeys(&s, "ix\x1b");
    try expectJournal(tmp.dir, "sub/.f.zig.journal", "abc\n", "xabc\n");
    try expectError(error.FileNotFound, tmp.dir.access(io, ".f.zig.journal", .{}));
}
