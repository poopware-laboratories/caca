//! Tests for `:recover` off the event loop: the journal is read and
//! replayed by a worker (`recovering.zig`), and the keys typed meanwhile
//! wait for it, as they wait for a load.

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

/// A session on "f" ("abc\n") with a journal left beside it holding one
/// change, whose workers run when the test says.
fn open(tmp: *std.testing.TmpDir) !Session {
    return openWith(tmp, &.{&ins_x});
}

fn openWith(tmp: *std.testing.TmpDir, sets: []const []const Change) !Session {
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    var j = try fs.journal.Journal.create(io, tmp.dir, "f", .of("abc\n"), fs.journal.max_journal);
    for (sets) |set| try j.append(io, set);
    j.close(io);
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    s.start_worker = worker.later;
    return s;
}

fn exists(dir: std.Io.Dir, path: []const u8) bool {
    dir.access(io, path, .{}) catch return false;
    return true;
}

test "session recover off: :recover reads the journal off the event loop" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s = try open(&tmp);
    defer s.deinit();
    try s.feed(":recover\r");
    try expect(s.recovering != null);
    try expectEqualStrings("reading \".f.journal\"", s.ed.message.text());
    try expectEqualStrings("abc\n", s.ed.doc.text());
    // Not over yet: collecting leaves it running.
    try s.collect();
    try expect(s.recovering != null);
    s.recovering.?.runNow();
    try s.collect();
    try expectEqual(null, s.recovering);
    try expectEqualStrings("xabc\n", s.ed.doc.text());
    try expectEqualStrings("replayed 1 change from \".f.journal\"; :w writes them", s.ed.message.text());
}

test "session recover off: keys typed meanwhile wait, then edit the replayed text" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s = try open(&tmp);
    defer s.deinit();
    try s.feed(":recover\riy");
    try s.feed("z");
    // A pause decodes them, and holds them still.
    try s.timeout();
    try expectEqualStrings("abc\n", s.ed.doc.text());
    s.recovering.?.runNow();
    try s.collect();
    try expectEqualStrings("yzxabc\n", s.ed.doc.text());
}

test "session recover off: keys past what it holds are dropped, and it says so" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s = try open(&tmp);
    defer s.deinit();
    s.max_held = 3;
    try s.feed(":recover\r");
    try s.feed("iyz");
    try s.feed("w");
    s.recovering.?.runNow();
    try s.collect();
    try expectEqualStrings("keys typed while reading were dropped", s.ed.message.text());
    try expectEqualStrings("yzxabc\n", s.ed.doc.text());
}

test "session recover off: settle finishes it and leaves the keys for later" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s = try open(&tmp);
    defer s.deinit();
    try s.feed(":recover\ri");
    s.settle();
    try expectEqual(null, s.recovering);
    try expectEqualStrings("xabc\n", s.ed.doc.text());
    try expect(s.waiting());
    try s.feed("q");
    try expectEqualStrings("qxabc\n", s.ed.doc.text());
}

test "session recover off: closing the session meanwhile stops it and keeps the journal" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    // Two changes: a replay would write them back as one, other bytes.
    var s = try openWith(&tmp, &.{ &ins_x, &ins_x });
    const before = try tmp.dir.readFileAlloc(io, ".f.journal", gpa, .limited(1 << 10));
    defer gpa.free(before);
    try s.feed(":recover\rix");
    s.deinit();
    // The one left, untouched: not replayed into a journal of its own.
    const after = try tmp.dir.readFileAlloc(io, ".f.journal", gpa, .limited(1 << 10));
    defer gpa.free(after);
    try expectEqualStrings(before, after);
    var buf: [8]u8 = undefined;
    try expectEqualStrings("abc\n", try tmp.dir.readFile(io, "f", &buf));
}

test "session recover off: a hang-up meanwhile stops it, and has nothing to recover" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s = try open(&tmp);
    defer s.deinit();
    try s.feed(":recover\r");
    var name: [@import("recovery.zig").max_name]u8 = undefined;
    try expect(s.recover(0, &name) == .none);
    try expectEqual(null, s.recovering);
    try expectEqualStrings("abc\n", s.ed.doc.text());
    try expect(exists(tmp.dir, ".f.journal"));
}

test "session recover off: one that cannot start says so, and keys go on" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s = try open(&tmp);
    defer s.deinit();
    var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    s.gpa = failing.allocator();
    try s.feed(":recover\r");
    s.gpa = gpa;
    try expectEqual(null, s.recovering);
    try expectEqualStrings("out of memory", s.ed.message.text());
    try s.feed("iy");
    try expectEqualStrings("yabc\n", s.ed.doc.text());
}

test "session recover off: a finished one wakes the loop through the notify pipe" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s = try open(&tmp);
    defer s.deinit();
    var fds: [2]std.posix.fd_t = undefined;
    try expectEqual(0, std.c.pipe(&fds));
    defer for (fds) |fd| {
        _ = std.c.close(fd);
    };
    s.notify = fds[1];
    s.start_worker = worker.onThread;
    try s.feed(":recover\r");
    var poll = [_]std.posix.pollfd{.{ .fd = fds[0], .events = std.posix.POLL.IN, .revents = 0 }};
    try expectEqual(1, try std.posix.poll(&poll, 5000));
    try s.collect();
    try expectEqualStrings("xabc\n", s.ed.doc.text());
}
