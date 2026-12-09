//! More tests for `:recover`: replays that change the text at its ends,
//! a journal that cannot be read, memory running short, and journals
//! left beside two open files.

const std = @import("std");
const Session = @import("session.zig").Session;
const Recovering = @import("recovering.zig").Recovering;
const worker = @import("worker.zig");
const fs = @import("../fs.zig");
const Change = @import("../buffer.zig").Change;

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

fn leave(dir: std.Io.Dir, target: []const u8, base: []const u8, sets: []const []const Change) !void {
    var j = try fs.journal.Journal.create(io, dir, target, .of(base), fs.journal.max_journal);
    for (sets) |set| try j.append(io, set);
    j.close(io);
}

fn read(dir: std.Io.Dir, path: []const u8) ![]u8 {
    return dir.readFileAlloc(io, path, gpa, .limited(1 << 20));
}

/// Replays `sets` left on `text` and checks the buffer gets `want`, with
/// its selection inside the text, and that `u` gives `text` back.
fn expectRecovers(text: []const u8, sets: []const []const Change, want: []const u8) !void {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = text });
    try leave(tmp.dir, "f", text, sets);
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    defer s.deinit();
    try feedKeys(&s, ":recover\r");
    try expectEqualStrings(want, s.ed.doc.text());
    try expect(s.ed.doc.primary().cursor < want.len);
    try feedKeys(&s, "u");
    try expectEqualStrings(text, s.ed.doc.text());
}

test "session recover more: a replay that cuts the last lines off" {
    const cut = [_]Change{.{ .start = 4, .end = 12, .text = "" }};
    try expectRecovers("abc\ndef\nghi\n", &.{&cut}, "abc\n");
}

test "session recover more: a replay that adds lines at the end" {
    const add = [_]Change{.{ .start = 4, .end = 4, .text = "def\nghi\n" }};
    try expectRecovers("abc\n", &.{&add}, "abc\ndef\nghi\n");
}

test "session recover more: a replay that leaves the text alike at both ends" {
    // `abab\n` to `ab\n`: either `ab` could be the one taken.
    const cut = [_]Change{.{ .start = 0, .end = 2, .text = "" }};
    try expectRecovers("abab\n", &.{&cut}, "ab\n");
}

test "session recover more: a replay down to a single newline" {
    const all = [_]Change{.{ .start = 0, .end = 3, .text = "" }};
    try expectRecovers("abc\n", &.{&all}, "\n");
}

test "session recover more: a replay that gives the same text back changes nothing" {
    const there = [_]Change{.{ .start = 0, .end = 0, .text = "x" }};
    const back = [_]Change{.{ .start = 0, .end = 1, .text = "" }};
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    try leave(tmp.dir, "f", "abc\n", &.{ &there, &back });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    defer s.deinit();
    try feedKeys(&s, ":recover\r");
    try expectEqualStrings("abc\n", s.ed.doc.text());
    try expectEqualStrings("replayed 2 changes from \".f.journal\"; :w writes them", s.ed.message.text());
}

test "session recover more: a journal that cannot be read is said and left" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    try tmp.dir.createDirPath(io, ".f.journal");
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    defer s.deinit();
    try feedKeys(&s, ":recover\r");
    try expect(std.mem.startsWith(u8, s.ed.message.text(), "cannot read \".f.journal\": "));
    try expectEqualStrings("abc\n", s.ed.doc.text());
    var dir = try tmp.dir.openDir(io, ".f.journal", .{});
    dir.close(io);
}

test "session recover more: out of memory leaves the text and the journal as they were" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "abc\n" });
    const ins = [_]Change{.{ .start = 0, .end = 0, .text = "x" }};
    try leave(tmp.dir, "f", "abc\n", &.{ &ins, &ins });
    const before = try read(tmp.dir, ".f.journal");
    defer gpa.free(before);
    var s: Session = try .init(gpa, io, tmp.dir, "f", 120, 5);
    defer s.deinit();
    var fail_index: usize = 0;
    while (true) : (fail_index += 1) {
        var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = fail_index });
        const a = failing.allocator();
        try expect(s.journals.recover(io, s.dir, &s.ed, false));
        const job = Recovering.start(a, io, s.dir, "f", s.ed.doc.text(), null, worker.later) catch |e| {
            try expectEqual(error.OutOfMemory, e);
            continue;
        };
        job.wait();
        s.journals.replayed(a, io, s.dir, &s.ed, job.take().?);
        job.destroy();
        if (!failing.has_induced_failure) break;
        // Reading or replaying, whichever ran short.
        try expect(std.mem.endsWith(u8, s.ed.message.text(), "out of memory"));
        try expectEqualStrings("abc\n", s.ed.doc.text());
        const after = try read(tmp.dir, ".f.journal");
        defer gpa.free(after);
        try expectEqualStrings(before, after);
    }
    try expect(fail_index > 0);
    try expectEqualStrings("xxabc\n", s.ed.doc.text());
}

test "session recover more: each open file's journal is its own" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "a", .data = "aa\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "b", .data = "bb\n" });
    const ins_a = [_]Change{.{ .start = 0, .end = 0, .text = "A" }};
    const ins_b = [_]Change{.{ .start = 0, .end = 0, .text = "B" }};
    try leave(tmp.dir, "a", "aa\n", &.{&ins_a});
    try leave(tmp.dir, "b", "bb\n", &.{&ins_b});
    var s: Session = try .init(gpa, io, tmp.dir, "a", 120, 5);
    defer s.deinit();
    try feedKeys(&s, ":e b\r");
    s.settle();
    try s.collect();
    try feedKeys(&s, ":recover!\r:b a\r:recover\r");
    try expectEqualStrings("Aaa\n", s.ed.doc.text());
    try feedKeys(&s, ":b b\r");
    try expectEqualStrings("bb\n", s.ed.doc.text());
    try feedKeys(&s, ":recover\r");
    try expectEqualStrings("no journal is left beside \"b\"", s.ed.message.text());
    // `a`'s journal now holds this session's changes, from its file.
    const bytes = try read(tmp.dir, ".a.journal");
    defer gpa.free(bytes);
    const got = (try @import("../journal.zig").replay.replay(gpa, bytes, "aa\n", 1 << 20)).replayed;
    defer gpa.free(got.text);
    try expectEqual(1, got.sets);
}
