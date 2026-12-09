//! Tests for what happens around a `:recover` read off the event loop
//! (`recovering.zig`): what starts no worker, what changes under it, and
//! the keys, pastes and commands typed while it runs.

const std = @import("std");
const Session = @import("session.zig").Session;
const worker = @import("worker.zig");
const fs = @import("../fs.zig");
const Change = @import("../buffer.zig").Change;

const io = std.testing.io;
const gpa = std.testing.allocator;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const ins_x = [_]Change{.{ .start = 0, .end = 0, .text = "x" }};

fn leave(dir: std.Io.Dir, target: []const u8, base: []const u8) !void {
    var j = try fs.journal.Journal.create(io, dir, target, .of(base), fs.journal.max_journal);
    try j.append(io, &ins_x);
    j.close(io);
}

fn exists(dir: std.Io.Dir, path: []const u8) bool {
    dir.access(io, path, .{}) catch return false;
    return true;
}

/// A session on "f" ("abc\n"), with a journal left beside it unless
/// `journal` is false, whose workers run when the test says.
fn open(tmp: *std.testing.TmpDir, journal: bool) !Session {
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    if (journal) try leave(tmp.dir, "f", "abc\n");
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    s.start_worker = worker.later;
    return s;
}

/// Runs the recovery in flight and reports it as the loop would.
fn finish(s: *Session) !void {
    s.recovering.?.runNow();
    try s.collect();
}

test "session recover wait: :recover! and a buffer without a journal start no read" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s = try open(&tmp, true);
    defer s.deinit();
    try s.feed(":recover!\r");
    try expectEqual(null, s.recovering);
    try expectEqualStrings("\".f.journal\" deleted", s.ed.message.text());
    try s.feed(":recover\r");
    try expectEqual(null, s.recovering);
    try expectEqualStrings("no journal is left beside \"f\"", s.ed.message.text());
}

test "session recover wait: a journal deleted before it is read is said gone, and journaling goes on" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s = try open(&tmp, true);
    defer s.deinit();
    try s.feed(":recover\r");
    try tmp.dir.deleteFile(io, ".f.journal");
    try finish(&s);
    try expectEqualStrings("no journal is left beside \"f\"", s.ed.message.text());
    try expectEqualStrings("abc\n", s.ed.doc.text());
    // The buffer keeps a journal of its own again.
    try s.feed("iy");
    try expect(exists(tmp.dir, ".f.journal"));
}

test "session recover wait: a refused journal leaves the text for the keys held meanwhile" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    try leave(tmp.dir, "f", "other\n");
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    defer s.deinit();
    s.start_worker = worker.later;
    try s.feed(":recover\riy");
    try finish(&s);
    // Not replayed: the keys edited the text as it was, and the
    // journal is left for a later look.
    try expectEqualStrings("yabc\n", s.ed.doc.text());
    try expect(exists(tmp.dir, ".f.journal"));
    try s.feed("\x1b");
    try s.timeout();
    try s.feed(":recover\r");
    try expect(s.recovering != null);
}

test "session recover wait: it waits for a save in flight, which is reported first" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s = try open(&tmp, true);
    defer s.deinit();
    try s.feed(":w\r");
    try expect(s.saving != null);
    try s.feed(":recover\r");
    try expectEqual(null, s.saving);
    // The save went in, and the journal stays offered: still the file's.
    try expect(s.recovering != null);
    try finish(&s);
    try expectEqualStrings("xabc\n", s.ed.doc.text());
}

test "session recover wait: an Escape typed meanwhile keeps its pause" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s = try open(&tmp, true);
    defer s.deinit();
    try s.feed(":recover\riy\x1b");
    try s.timeout();
    // A lone Escape, then a key: not Alt and the key.
    try s.feed("i");
    try s.timeout();
    try s.feed("z");
    try finish(&s);
    try expectEqualStrings("yzxabc\n", s.ed.doc.text());
    try expectEqualStrings("insert", @tagName(s.ed.mode));
}

test "session recover wait: a paste typed meanwhile goes in once it is over" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s = try open(&tmp, true);
    defer s.deinit();
    try s.feed(":recover\ri\x1b[200~pasted\x1b[201~");
    try s.timeout();
    try finish(&s);
    try expectEqualStrings("pastedxabc\n", s.ed.doc.text());
}

test "session recover wait: an :e typed meanwhile reads its file once the replay is in" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "g", .data = "g\n" });
    var s = try open(&tmp, true);
    defer s.deinit();
    try s.feed(":recover\r:e g\r");
    try expectEqual(null, s.loading);
    try finish(&s);
    try expect(s.loading != null);
    s.loading.?.runNow();
    try s.collect();
    try expectEqualStrings("g\n", s.ed.doc.text());
    // The replayed buffer is kept, unsaved, behind it.
    try s.feed(":bp\r");
    try expectEqualStrings("xabc\n", s.ed.doc.text());
    try expect(s.ed.doc.isModified());
}

test "session recover wait: a :q typed meanwhile is refused over the replay it waited for" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s = try open(&tmp, true);
    defer s.deinit();
    try s.feed(":recover\r:q\r");
    try expect(!s.done());
    try finish(&s);
    try expect(!s.done());
    try expectEqualStrings("unsaved changes; :q! discards them", s.ed.message.text());
}

test "session recover wait: a buffer switch typed meanwhile comes after the replay, in its own buffer" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "g", .data = "g\n" });
    var s = try open(&tmp, true);
    defer s.deinit();
    try s.feed(":e g\r");
    s.loading.?.runNow();
    try s.collect();
    try s.feed(":bp\r");
    try expectEqualStrings("abc\n", s.ed.doc.text());
    try s.feed(":recover\r:bn\riy");
    try finish(&s);
    try expectEqualStrings("yg\n", s.ed.doc.text());
    try s.feed("\x1b");
    try s.timeout();
    try s.feed(":bp\r");
    try expectEqualStrings("xabc\n", s.ed.doc.text());
}
