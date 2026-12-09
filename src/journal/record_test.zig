//! Tests for `record.zig`: change sets through the journal's bytes and
//! back, and every way a record can be cut short or damaged.

const std = @import("std");
const record = @import("record.zig");
const Change = @import("../buffer.zig").change.Change;

const gpa = std.testing.allocator;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// `changes` encoded; caller owns the bytes.
fn encoded(changes: []const Change) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    try record.encode(&out.writer, changes);
    return out.toOwnedSlice();
}

fn expectSame(want: []const Change, got: []const Change) !void {
    try expectEqual(want.len, got.len);
    for (want, got) |w, g| {
        try expectEqual(w.start, g.start);
        try expectEqual(w.end, g.end);
        try expectEqualStrings(w.text, g.text);
    }
}

fn expectRoundTrip(changes: []const Change) !void {
    const bytes = try encoded(changes);
    defer gpa.free(bytes);
    try expectEqual(record.size(changes), bytes.len);
    const next = try record.decode(gpa, bytes);
    const got = next.record;
    defer gpa.free(got.changes);
    try expectEqual(bytes.len, got.used);
    try expectSame(changes, got.changes);
}

test "record: a change set comes back as it went in" {
    try expectRoundTrip(&.{.{ .start = 3, .end = 3, .text = "inserted" }});
    try expectRoundTrip(&.{
        .{ .start = 0, .end = 2, .text = "" },
        .{ .start = 5, .end = 5, .text = "a" },
        .{ .start = 5, .end = 9, .text = "b\nc" },
    });
    // Positions past 4 GiB, and any bytes in the text.
    try expectRoundTrip(&.{.{ .start = 1 << 40, .end = (1 << 40) + 7, .text = "\x00\xff\x1b[2J\r\n" }});
}

test "record: an empty change set is a record too" {
    try expectRoundTrip(&.{});
}

test "record: no bytes left is the end, not a torn record" {
    try expectEqual(.end, try record.decode(gpa, ""));
}

test "record: records follow one another, each saying where it ends" {
    const a = [_]Change{.{ .start = 0, .end = 0, .text = "one" }};
    const b = [_]Change{.{ .start = 1, .end = 2, .text = "two" }};
    const first = try encoded(&a);
    defer gpa.free(first);
    const second = try encoded(&b);
    defer gpa.free(second);
    const both = try std.mem.concat(gpa, u8, &.{ first, second });
    defer gpa.free(both);
    const one = (try record.decode(gpa, both)).record;
    defer gpa.free(one.changes);
    try expectSame(&a, one.changes);
    const two = (try record.decode(gpa, both[one.used..])).record;
    defer gpa.free(two.changes);
    try expectSame(&b, two.changes);
    try expectEqual(.end, try record.decode(gpa, both[one.used + two.used ..]));
}

test "record: a record cut short anywhere is torn, as an append a crash stopped" {
    const bytes = try encoded(&.{
        .{ .start = 1, .end = 4, .text = "abc" },
        .{ .start = 9, .end = 9, .text = "de" },
    });
    defer gpa.free(bytes);
    for (1..bytes.len) |n| try expectEqual(.torn, try record.decode(gpa, bytes[0..n]));
}

test "record: any byte changed makes the record torn" {
    const bytes = try encoded(&.{.{ .start = 2, .end = 6, .text = "xyz" }});
    defer gpa.free(bytes);
    for (0..bytes.len) |i| {
        for ([_]u8{ 0x01, 0x80 }) |bit| {
            bytes[i] ^= bit;
            defer bytes[i] ^= bit;
            try expectEqual(.torn, try record.decode(gpa, bytes));
        }
    }
}

test "record: a count larger than the bytes can hold is torn, without allocating it" {
    // Tag, a count of 2^32 - 1 and nothing else: decoding must not ask for
    // room for four billion changes.
    var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    try expectEqual(.torn, try record.decode(failing.allocator(), "c\xff\xff\xff\xff"));
    try expectEqual(0, failing.allocations);
}

test "record: a text length past the bytes there is torn" {
    var bytes = try encoded(&.{.{ .start = 0, .end = 0, .text = "ab" }});
    defer gpa.free(bytes);
    // The text length follows the tag, the count, start and end.
    std.mem.writeInt(u32, bytes[1 + 4 + 16 ..][0..4], 0xffff_ffff, .little);
    try expectEqual(.torn, try record.decode(gpa, bytes));
}

test "record: a change whose end comes before its start is torn" {
    var bytes = try encoded(&.{.{ .start = 4, .end = 4, .text = "" }});
    defer gpa.free(bytes);
    // End 3 with start 4, the checksum made right again: only the order is
    // wrong.
    std.mem.writeInt(u64, bytes[1 + 4 + 8 ..][0..8], 3, .little);
    const sum = std.hash.Crc32.hash(bytes[0 .. bytes.len - 4]);
    std.mem.writeInt(u32, bytes[bytes.len - 4 ..][0..4], sum, .little);
    try expectEqual(.torn, try record.decode(gpa, bytes));
}

test "record: a text longer than a record may hold is refused before writing" {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    // Only the length is looked at: the text is never read.
    var one: [1]u8 = .{'x'};
    const huge = @as([*]const u8, &one)[0 .. record.max_text + 1];
    try std.testing.expectError(error.TextTooLong, record.encode(&out.writer, &.{.{ .start = 0, .end = 0, .text = huge }}));
    try expectEqual(0, out.written().len);
}

fn decodeAll(a: std.mem.Allocator, bytes: []const u8) !void {
    const got = (try record.decode(a, bytes)).record;
    a.free(got.changes);
}

test "record: decoding out of memory fails cleanly" {
    const bytes = try encoded(&.{ .{ .start = 0, .end = 1, .text = "a" }, .{ .start = 2, .end = 3, .text = "b" } });
    defer gpa.free(bytes);
    try std.testing.checkAllAllocationFailures(gpa, decodeAll, .{bytes});
}
