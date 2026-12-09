//! More tests for `journal.zig`: failed writes, records larger than its
//! write buffer, the limit and the name at their bounds, and removal
//! racing someone else's.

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
    return dir.readFileAlloc(io, path, gpa, .limited(64 << 20));
}

test "journal more: a write that fails stops the journal, the records before it kept" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var j = try journal.Journal.create(io, tmp.dir, "f", .of(""), journal.max_journal);
    try j.append(io, &.{.{ .start = 0, .end = 0, .text = "kept" }});
    const kept = j.written;
    // The same file, open for reading only: every write to it fails.
    const writable = j.file;
    j.file = try tmp.dir.openFile(io, ".f.journal", .{});
    writable.close(io);
    try expect(std.meta.isError(j.append(io, &.{.{ .start = 0, .end = 0, .text = "lost" }})));
    try expectEqual(kept, j.written);
    // Broken stays broken: a record after a torn one would never replay.
    try expectError(error.Broken, j.append(io, &.{}));
    j.close(io);
    const bytes = try read(tmp.dir, ".f.journal");
    defer gpa.free(bytes);
    try expectEqual(kept, bytes.len);
}

test "journal more: records larger than the write buffer, many in a row, read back whole" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var j = try journal.Journal.create(io, tmp.dir, "f", .of("base"), journal.max_journal);
    defer j.close(io);
    var prng: std.Random.DefaultPrng = .init(0x6a6f75726e);
    const r = prng.random();
    var texts: [20][]u8 = undefined;
    for (&texts, 0..) |*t, i| {
        // Every fourth record is over 4 KiB, the journal's write buffer.
        t.* = try gpa.alloc(u8, if (i % 4 == 0) 10_000 + i else r.uintAtMost(usize, 300));
        r.bytes(t.*);
    }
    defer for (texts) |t| gpa.free(t);
    for (texts, 0..) |t, i| try j.append(io, &.{.{ .start = i, .end = i, .text = t }});
    const bytes = try read(tmp.dir, ".f.journal");
    defer gpa.free(bytes);
    try expectEqual(j.written, bytes.len);
    var rest = bytes[jr.header.len..];
    for (texts, 0..) |t, i| {
        const got = (try jr.record.decode(gpa, rest)).record;
        defer gpa.free(got.changes);
        try expectEqual(i, got.changes[0].start);
        try std.testing.expectEqualSlices(u8, t, got.changes[0].text);
        rest = rest[got.used..];
    }
    try expectEqual(.end, try jr.record.decode(gpa, rest));
}

test "journal more: a change set ending exactly at the limit is taken, one byte more is not" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const set = [_]Change{.{ .start = 0, .end = 0, .text = "12345" }};
    const room = jr.header.len + jr.record.size(&set);
    var at = try journal.Journal.create(io, tmp.dir, "a", .of(""), room);
    defer at.close(io);
    try at.append(io, &set);
    try expectEqual(room, at.written);
    var over = try journal.Journal.create(io, tmp.dir, "b", .of(""), room - 1);
    defer over.close(io);
    try expectError(error.Full, over.append(io, &set));
    try expectEqual(jr.header.len, over.written);
}

test "journal more: an empty change set is a record, and replays as nothing" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var j = try journal.Journal.create(io, tmp.dir, "f", .of(""), journal.max_journal);
    defer j.close(io);
    try j.append(io, &.{});
    const bytes = try read(tmp.dir, ".f.journal");
    defer gpa.free(bytes);
    const got = (try jr.record.decode(gpa, bytes[jr.header.len..])).record;
    defer gpa.free(got.changes);
    try expectEqual(0, got.changes.len);
}

test "journal more: a name that fits exactly is kept whole, one byte longer is cut" {
    var buf: [journal.max_name]u8 = undefined;
    // A dot, the name and ".journal" fill `max_name` exactly.
    var whole: [journal.max_name - 1 - 8]u8 = @splat('a');
    try expectEqual(journal.max_name, journal.name(&buf, &whole).len);
    try expect(std.mem.startsWith(u8, journal.name(&buf, &whole)[1..], &whole));
    var longer: [whole.len + 1]u8 = @splat('a');
    const cut = journal.name(&buf, &longer);
    try expectEqual(journal.max_name, cut.len);
    try expect(std.mem.endsWith(u8, cut, ".journal"));
}

test "journal more: a document named through ./ has its journal there too" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var j = try journal.Journal.create(io, tmp.dir, "./f", .of(""), journal.max_journal);
    defer j.close(io);
    try expectEqualStrings("./.f.journal", j.path());
    try tmp.dir.access(io, ".f.journal", .{});
}

test "journal more: removing one someone else deleted says so" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var j = try journal.Journal.create(io, tmp.dir, "f", .of(""), journal.max_journal);
    try tmp.dir.deleteFile(io, ".f.journal");
    try expectError(error.FileNotFound, j.remove(io, tmp.dir));
}

test "journal more: a journal refused for its limit can still be removed" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var j = try journal.Journal.create(io, tmp.dir, "f", .of(""), jr.header.len);
    try expectError(error.Full, j.append(io, &.{}));
    try j.remove(io, tmp.dir);
    try expectError(error.FileNotFound, tmp.dir.access(io, ".f.journal", .{}));
}
