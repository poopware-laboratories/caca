//! Tests that run a session's save and load when the test chooses
//! (`worker.later`), so what happens between keys and a worker's answer
//! is the same on every run.

const std = @import("std");
const Session = @import("session.zig").Session;
const worker = @import("worker.zig");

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

test "session worker: a save not yet run is not reported, then is once it ran" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "a\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "f", 20, 5);
    defer s.deinit();
    s.start_worker = worker.later;
    try feedKeys(&s, "ix\x1b:w\r");
    const job = s.saving.?;
    try expect(!job.isFinished());
    try expectEqualStrings("writing \"f\"", s.ed.message.text());
    // Nothing is written yet, whatever the keys and wakes meanwhile.
    try feedKeys(&s, "iy\x1b");
    try s.collect();
    try expect(s.saving != null);
    var buf: [16]u8 = undefined;
    try expectEqualStrings("a\n", try tmp.dir.readFile(io, "f", &buf));
    job.runNow();
    try expect(job.isFinished());
    try s.collect();
    try expectEqual(null, s.saving);
    try expectEqualStrings("xa\n", try tmp.dir.readFile(io, "f", &buf));
    try expectEqualStrings("\"f\" written, 1 line", s.ed.message.text());
    try expect(s.ed.doc.isModified());
}

test "session worker: a load not yet run holds the keys, then types them into the file read" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "b", .data = "second\n" });
    var s: Session = try .init(gpa, io, tmp.dir, "a", 20, 5);
    defer s.deinit();
    s.start_worker = worker.later;
    try feedKeys(&s, ":e b\r");
    const job = s.loading.?;
    try feedKeys(&s, "d");
    try s.collect();
    try expect(s.loading != null);
    try expectEqual(1, s.ed.bufferCount());
    job.runNow();
    try s.collect();
    try expectEqual(null, s.loading);
    try expectEqual(2, s.ed.bufferCount());
    try expectEqualStrings("econd\n", s.ed.doc.text());
}

test "session worker: settling runs a job nobody ran" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s: Session = try .init(gpa, io, tmp.dir, "f", 20, 5);
    defer s.deinit();
    s.start_worker = worker.later;
    try feedKeys(&s, "ix\x1b:w\r");
    s.settle();
    try expectEqual(null, s.saving);
    var buf: [16]u8 = undefined;
    try expectEqualStrings("x\n", try tmp.dir.readFile(io, "f", &buf));
}

test "session worker: running a job twice runs it once" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var s: Session = try .init(gpa, io, tmp.dir, "f", 20, 5);
    defer s.deinit();
    s.start_worker = worker.later;
    try feedKeys(&s, "ix\x1b:w\r");
    const job = s.saving.?;
    job.runNow();
    // A second write would fail: the file changed since the first.
    job.runNow();
    try s.collect();
    try expectEqualStrings("\"f\" written, 1 line", s.ed.message.text());
}
