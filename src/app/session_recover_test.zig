//! Tests for a journal an earlier session left beside a file: said when
//! the file is opened, replayed into its buffer by `:recover`, deleted
//! by `:recover!`, and refused, left as it is, when it was written
//! against other contents.

const std = @import("std");
const Session = @import("session.zig").Session;
const jr = @import("../journal.zig");
const fs = @import("../fs.zig");
const buffer = @import("../buffer.zig");
const Change = buffer.Change;

const io = std.testing.io;
const gpa = std.testing.allocator;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

fn feedKeys(s: *Session, keys: []const u8) !void {
    for (keys) |*b| {
        try s.feed(b[0..1]);
        try s.timeout();
        // A :recover reads off the loop: its answer is in before the
        // next key.
        if (s.recovering != null) s.settle();
    }
}

fn exists(dir: std.Io.Dir, path: []const u8) bool {
    dir.access(io, path, .{}) catch return false;
    return true;
}

/// Leaves the journal of `target` holding `sets` on `base`, as a crash
/// would.
fn leave(dir: std.Io.Dir, target: []const u8, base: []const u8, sets: []const []const Change) !void {
    var j = try fs.journal.Journal.create(io, dir, target, .of(base), fs.journal.max_journal);
    for (sets) |set| try j.append(io, set);
    j.close(io);
}

fn read(dir: std.Io.Dir, path: []const u8) ![]u8 {
    return dir.readFileAlloc(io, path, gpa, .limited(1 << 20));
}

/// Checks that the journal at `path` starts from `base` and replays to
/// `want`.
fn expectJournal(dir: std.Io.Dir, path: []const u8, base: []const u8, want: []const u8) !void {
    const bytes = try read(dir, path);
    defer gpa.free(bytes);
    const got = try jr.replay.replay(gpa, bytes, base, 1 << 20);
    defer gpa.free(got.replayed.text);
    try expectEqualStrings(want, got.replayed.text);
    try expect(!got.replayed.rest);
}

const ins_x = [_]Change{.{ .start = 0, .end = 0, .text = "x" }};
const ins_y = [_]Change{.{ .start = 2, .end = 2, .text = "y" }};

const left_message = "\".f.journal\" is left from an earlier session: :recover replays it, :recover! deletes it";

test "session recover: opening a file with a journal says so, and touches neither" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    try leave(tmp.dir, "f", "abc\n", &.{&ins_x});
    const before = try read(tmp.dir, ".f.journal");
    defer gpa.free(before);
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    try expectEqualStrings(left_message, s.ed.message.text());
    try expectEqualStrings("abc\n", s.ed.doc.text());
    // Changes go on without a journal of their own, and say nothing.
    try feedKeys(&s, "iz");
    try expectEqualStrings("", s.ed.message.text());
    try feedKeys(&s, "\x1b:q!\r");
    s.deinit();
    // Not even a quit removes it: only :recover and :recover! do.
    const after = try read(tmp.dir, ".f.journal");
    defer gpa.free(after);
    try expectEqualStrings(before, after);
}

test "session recover: :recover replays it as one change that undoes" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    try leave(tmp.dir, "f", "abc\n", &.{ &ins_x, &ins_y });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    defer s.deinit();
    try feedKeys(&s, ":recover\r");
    try expectEqualStrings("xaybc\n", s.ed.doc.text());
    try expect(s.ed.doc.isModified());
    try expectEqualStrings("replayed 2 changes from \".f.journal\"; :w writes them", s.ed.message.text());
    // The journal now is this session's: from the file's text, holding
    // the replay.
    try expectJournal(tmp.dir, ".f.journal", "abc\n", "xaybc\n");
    try feedKeys(&s, "u");
    try expectEqualStrings("abc\n", s.ed.doc.text());
    try expectJournal(tmp.dir, ".f.journal", "abc\n", "abc\n");
    try feedKeys(&s, "U:w\r");
    s.settle();
    try expect(!exists(tmp.dir, ".f.journal"));
    var buf: [16]u8 = undefined;
    try expectEqualStrings("xaybc\n", try tmp.dir.readFile(io, "f", &buf));
}

test "session recover: :recover! deletes it unread and journaling goes on" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    try leave(tmp.dir, "f", "abc\n", &.{&ins_x});
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    defer s.deinit();
    try feedKeys(&s, "iz\x1b:recover!\r");
    try expectEqualStrings("\".f.journal\" deleted", s.ed.message.text());
    try expect(!exists(tmp.dir, ".f.journal"));
    try expectEqualStrings("zabc\n", s.ed.doc.text());
    // The change made before is in the next journal's starting text.
    try feedKeys(&s, "iw\x1b");
    try expectJournal(tmp.dir, ".f.journal", "zabc\n", "zwabc\n");
}

test "session recover: one written against other contents is refused and left" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    try leave(tmp.dir, "f", "older text\n", &.{&ins_x});
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    defer s.deinit();
    try feedKeys(&s, ":recover\r");
    try expectEqualStrings("\".f.journal\" was written against other contents than \"f\" has; it is left as it is", s.ed.message.text());
    try expectEqualStrings("abc\n", s.ed.doc.text());
    try expect(!s.ed.doc.isModified());
    try expectJournal(tmp.dir, ".f.journal", "older text\n", "xolder text\n");
}

test "session recover: changes made since opening make it refused too" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    try leave(tmp.dir, "f", "abc\n", &.{&ins_x});
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    defer s.deinit();
    try feedKeys(&s, "iz\x1b:recover\r");
    try expectEqualStrings("\".f.journal\" was written against other contents than \"f\" has; it is left as it is", s.ed.message.text());
    // Undone, the text is the one it was written against again.
    try feedKeys(&s, "u:recover\r");
    try expectEqualStrings("xabc\n", s.ed.doc.text());
}

test "session recover: what is not a journal is never read as one" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = ".f.journal", .data = "some other program's file" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    defer s.deinit();
    try expectEqualStrings(left_message, s.ed.message.text());
    try feedKeys(&s, ":recover\r");
    try expectEqualStrings("\".f.journal\" is not a journal this caca can read; it is left as it is", s.ed.message.text());
    try expectEqualStrings("abc\n", s.ed.doc.text());
    var buf: [32]u8 = undefined;
    try expectEqualStrings("some other program's file", try tmp.dir.readFile(io, ".f.journal", &buf));
}

test "session recover: a journal cut short replays its whole changes and says the rest was lost" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    try leave(tmp.dir, "f", "abc\n", &.{ &ins_x, &ins_y });
    const whole = try read(tmp.dir, ".f.journal");
    defer gpa.free(whole);
    try tmp.dir.writeFile(io, .{ .sub_path = ".f.journal", .data = whole[0 .. whole.len - 2] });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    defer s.deinit();
    try feedKeys(&s, ":recover\r");
    try expectEqualStrings("xabc\n", s.ed.doc.text());
    try expectEqualStrings("replayed 1 change from \".f.journal\"; :w writes them; the rest of it was damaged", s.ed.message.text());
}

test "session recover: one that holds no changes is deleted" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    try leave(tmp.dir, "f", "abc\n", &.{});
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    defer s.deinit();
    try feedKeys(&s, ":recover\r");
    try expectEqualStrings("\".f.journal\" held no changes; deleted", s.ed.message.text());
    try expect(!exists(tmp.dir, ".f.journal"));
    try expect(!s.ed.doc.isModified());
}

test "session recover: without a journal, or a file, there is nothing to recover" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    defer s.deinit();
    try feedKeys(&s, ":recover\r");
    try expectEqualStrings("no journal is left beside \"f\"", s.ed.message.text());
    try feedKeys(&s, ":recover!\r");
    try expectEqualStrings("no journal is left beside \"f\"", s.ed.message.text());
    var scratch: Session = try .init(gpa, io, tmp.dir, null, 120, 5);
    defer scratch.deinit();
    try feedKeys(&scratch, ":recover\r");
    try expectEqualStrings("no file name; a buffer without one has no journal", scratch.ed.message.text());
}

test "session recover: a file opened with :e says so too, and recovers in its buffer" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "a", .data = "aa\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    try leave(tmp.dir, "f", "abc\n", &.{&ins_x});
    var s: Session = try .init(gpa, io, tmp.dir, "a", 120, 5);
    defer s.deinit();
    try feedKeys(&s, ":e f\r");
    s.settle();
    try s.collect();
    try expectEqualStrings(left_message, s.ed.message.text());
    try feedKeys(&s, ":recover\r");
    try expectEqualStrings("xabc\n", s.ed.doc.text());
    try feedKeys(&s, ":b a\r");
    try expectEqualStrings("aa\n", s.ed.doc.text());
    try expect(!s.ed.doc.isModified());
}

test "session recover: a save leaves it where it is, still offered" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    try leave(tmp.dir, "f", "abc\n", &.{&ins_x});
    const before = try read(tmp.dir, ".f.journal");
    defer gpa.free(before);
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    defer s.deinit();
    try feedKeys(&s, "iz\x1b:w\r");
    s.settle();
    try feedKeys(&s, "iw");
    try expectEqualStrings("", s.ed.message.text());
    const after = try read(tmp.dir, ".f.journal");
    defer gpa.free(after);
    try expectEqualStrings(before, after);
    // Written against the text before the save: refused now.
    try feedKeys(&s, "\x1b:recover\r");
    try expectEqualStrings("\".f.journal\" was written against other contents than \"f\" has; it is left as it is", s.ed.message.text());
}
