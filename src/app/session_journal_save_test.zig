//! Tests for the crash journal around saves (`journaling.zig`): changes
//! made while a save is written, saves that fail, saves to another
//! file, and a journal that stopped, which a save starts again.

const std = @import("std");
const Session = @import("session.zig").Session;
const Journals = @import("journaling.zig").Journals;
const Editor = @import("editor.zig").Editor;
const worker = @import("worker.zig");
const jr = @import("../journal.zig");
const buffer = @import("../buffer.zig");

const io = std.testing.io;
const gpa = std.testing.allocator;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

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

/// Checks that the journal at `path` starts from `base` and replays to
/// `want`, every record whole.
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

test "session journal save: changes made during a save that fails are journaled once" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 40, 5);
    defer s.deinit();
    s.start_worker = worker.later;
    try feedKeys(&s, "ix\x1b:w\riy\x1b");
    // Changed on disk before the save runs: it is refused.
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "other\n" });
    s.saving.?.runNow();
    try s.collect();
    try expect(s.ed.doc.isModified());
    try feedKeys(&s, "iz\x1b");
    try expectEqualStrings("xyzabc\n", s.ed.doc.text());
    try expectJournal(tmp.dir, ".f.journal", "abc\n", "xyzabc\n");
}

test "session journal save: a journal that fills during a save starts again once it is in" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 80, 5);
    defer s.deinit();
    s.start_worker = worker.later;
    const one = [_]buffer.Change{.{ .start = 0, .end = 0, .text = "x" }};
    s.journals.limit = jr.header.len + jr.record.size(&one);
    try feedKeys(&s, "ix\x1b:w\riy");
    try expectEqualStrings("cannot journal \"f\": the journal is full; editing goes on", s.ed.message.text());
    try feedKeys(&s, "\x1b");
    s.saving.?.runNow();
    try s.collect();
    // The change made during the save fits the new journal.
    try expectJournal(tmp.dir, ".f.journal", "xabc\n", "xyabc\n");
}

test "session journal save: a journal stopped for want of memory starts again on a save" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 80, 5);
    defer s.deinit();
    try feedKeys(&s, "ix\x1b");
    s.ed.doc.applied.?.lost = true;
    try feedKeys(&s, "iy\x1b:w\r");
    s.settle();
    try expect(!exists(tmp.dir, ".f.journal"));
    try feedKeys(&s, "iz");
    try expectEqualStrings("", s.ed.message.text());
    try expectJournal(tmp.dir, ".f.journal", "xyabc\n", "xyzabc\n");
}

test "session journal save: undoing past a save is journaled from the saved text" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 40, 5);
    defer s.deinit();
    try feedKeys(&s, "ix\x1b:w\r");
    s.settle();
    try feedKeys(&s, "u");
    try expectEqualStrings("abc\n", s.ed.doc.text());
    try expectJournal(tmp.dir, ".f.journal", "xabc\n", "abc\n");
}

test "session journal save: a copy written elsewhere leaves the journal going" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 40, 5);
    defer s.deinit();
    try feedKeys(&s, "ix\x1b:w g\r");
    s.settle();
    try expect(exists(tmp.dir, "g"));
    try expect(s.ed.doc.isModified());
    try expect(!exists(tmp.dir, ".g.journal"));
    try feedKeys(&s, "iy\x1b");
    try expectJournal(tmp.dir, ".f.journal", "abc\n", "xyabc\n");
}

test "session journal save: a buffer without a file journals once saved under a name" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s: Session = try .init(gpa, io, tmp.dir, null, 40, 5);
    defer s.deinit();
    try feedKeys(&s, "ix\x1b:w g\r");
    s.settle();
    try expectEqualStrings("g", s.ed.path.?);
    try expect(!exists(tmp.dir, ".g.journal"));
    try feedKeys(&s, "iy\x1b");
    try expectJournal(tmp.dir, ".g.journal", "x\n", "xy\n");
}

test "session journal save: a file in a missing directory cannot be journaled, said once" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s: Session = try .init(gpa, io, tmp.dir, "gone/f", 80, 5);
    defer s.deinit();
    try feedKeys(&s, "ix");
    try expectEqualStrings("cannot journal \"gone/f\": no such file or directory; editing goes on", s.ed.message.text());
    try feedKeys(&s, "y");
    try expectEqualStrings("", s.ed.message.text());
    try expectEqualStrings("xy\n", s.ed.doc.text());
}

test "journals: a buffer missed for want of memory is followed from the next call" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var ed: Editor = try .init(gpa, "f", "abc\n");
    defer ed.deinit();
    var j: Journals = .{};
    defer j.deinit(gpa, io, tmp.dir, true);
    var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    j.sync(failing.allocator(), io, tmp.dir, &ed);
    try expectEqualStrings("out of memory", ed.message.text());
    try expectEqual(null, ed.doc.applied);
    j.sync(gpa, io, tmp.dir, &ed);
    try expect(ed.doc.applied != null);
    try ed.doc.edit(&.{.{ .start = 0, .end = 0, .text = "x" }}, &.{.at(0)}, 0);
    j.sync(gpa, io, tmp.dir, &ed);
    try expectJournal(tmp.dir, ".f.journal", "abc\n", "xabc\n");
}

test "journals: following the buffers open leaks nothing when memory runs short" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const Track = struct {
        fn run(a: std.mem.Allocator, dir: std.Io.Dir) !void {
            var ed: Editor = try .init(gpa, "a", "aa\n");
            defer ed.deinit();
            try ed.open("b", "bb\n");
            var j: Journals = .{};
            defer j.deinit(a, io, dir, true);
            try j.track(a, io, dir, &ed);
            try expectEqual(2, j.entries.items.len);
        }
    };
    try std.testing.checkAllAllocationFailures(gpa, Track.run, .{tmp.dir});
}

test "journals: a parked buffer's changes are written too, each to its own journal" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var ed: Editor = try .init(gpa, "a", "aa\n");
    defer ed.deinit();
    try ed.open("b", "bb\n");
    var j: Journals = .{};
    try j.track(gpa, io, tmp.dir, &ed);
    // `a` is parked; both change before the next call.
    try @import("buffers.zig").document(&ed, 0).edit(&.{.{ .start = 0, .end = 0, .text = "x" }}, &.{.at(0)}, 0);
    try ed.doc.edit(&.{.{ .start = 2, .end = 2, .text = "y" }}, &.{.at(0)}, 0);
    j.sync(gpa, io, tmp.dir, &ed);
    try expectJournal(tmp.dir, ".a.journal", "aa\n", "xaa\n");
    try expectJournal(tmp.dir, ".b.journal", "bb\n", "bby\n");
    // Ended without a quit: both are kept for a later start.
    j.deinit(gpa, io, tmp.dir, false);
    try expect(exists(tmp.dir, ".a.journal"));
    try expect(exists(tmp.dir, ".b.journal"));
}
