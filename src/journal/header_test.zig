//! Tests for `header.zig`: the start of a journal, the text it applies
//! to, and every way the bytes there can fail to be one.

const std = @import("std");
const header = @import("header.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

test "header: a base comes back as it went in, the records after it" {
    const base = header.Base.of("one\ntwo\n");
    var bytes: [header.len + 7]u8 = undefined;
    bytes[0..header.len].* = header.encode(base);
    bytes[header.len..].* = "records".*;
    const got = header.decode(&bytes).base;
    try expectEqual(base, got);
    try expectEqualSlices("records", bytes[header.len..]);
}

fn expectEqualSlices(want: []const u8, got: []const u8) !void {
    try std.testing.expectEqualStrings(want, got);
}

test "header: a base is the text's length and hash" {
    const a = header.Base.of("abc");
    try expectEqual(3, a.len);
    try expectEqual(a, header.Base.of("abc"));
    // Another text of the same length, and the same text one byte longer.
    try expect(!std.meta.eql(a, header.Base.of("abd")));
    try expect(!std.meta.eql(a, header.Base.of("abc\n")));
    try expectEqual(0, header.Base.of("").len);
}

test "header: a journal applies only to the text it was written against" {
    const base = header.Base.of("hello\n");
    try expect(base.matches("hello\n"));
    try expect(!base.matches("hello"));
    try expect(!base.matches("jello\n"));
    try expect(!base.matches(""));
    try expect(header.Base.of("").matches(""));
}

test "header: bytes shorter than a header are torn, none at all included" {
    const bytes = header.encode(header.Base.of("x"));
    for (0..header.len) |n| try expectEqual(.torn, header.decode(bytes[0..n]));
}

test "header: a file that does not start with the magic is not a journal" {
    var bytes = header.encode(header.Base.of("x"));
    bytes[0] = 'X';
    try expectEqual(.not_journal, header.decode(&bytes));
    try expectEqual(.not_journal, header.decode("plain text that is long enough to be a header"));
}

test "header: another version of the format is said, not misread" {
    var bytes = header.encode(header.Base.of("x"));
    bytes[7] = '2';
    try expectEqual(.other_version, header.decode(&bytes));
}

test "header: any byte after the magic changed makes it torn" {
    var bytes = header.encode(header.Base.of("some text\n"));
    for (8..header.len) |i| {
        bytes[i] ^= 0x10;
        defer bytes[i] ^= 0x10;
        try expectEqual(.torn, header.decode(&bytes));
    }
}

test "header: the length is kept whole, past 4 GiB" {
    const base: header.Base = .{ .len = 5 << 32, .hash = 0x0123_4567_89ab_cdef };
    const got = header.decode(&header.encode(base)).base;
    try expectEqual(base, got);
}

test "header: the bytes of a header are fixed, so every build reads every other's" {
    // XxHash64 of "abc" with seed 0 is 0x44bc2cf5ad770999, as published
    // with the algorithm; a different hash would refuse every journal.
    const base = header.Base.of("abc");
    try expectEqual(0x44bc2cf5ad770999, base.hash);
    const bytes = header.encode(base);
    try std.testing.expectEqualSlices(u8, "CACAJNL1", bytes[0..8]);
    try std.testing.expectEqualSlices(u8, &.{ 3, 0, 0, 0, 0, 0, 0, 0 }, bytes[8..16]);
    try std.testing.expectEqualSlices(u8, &.{ 0x99, 0x09, 0x77, 0xad, 0xf5, 0x2c, 0xbc, 0x44 }, bytes[16..24]);
    try expectEqual(std.hash.Crc32.hash(bytes[0..24]), std.mem.readInt(u32, bytes[24..28], .little));
    try expectEqual(28, header.len);
}

test "header: one byte changed anywhere in a large text no longer matches" {
    const gpa = std.testing.allocator;
    const text = try gpa.alloc(u8, 1 << 20);
    defer gpa.free(text);
    var prng: std.Random.DefaultPrng = .init(0x68656164);
    prng.random().bytes(text);
    const base = header.Base.of(text);
    try expect(base.matches(text));
    var at: usize = 0;
    while (at < text.len) : (at += 4093) {
        text[at] +%= 1;
        defer text[at] -%= 1;
        try expect(!base.matches(text));
    }
    // Cut short by one byte, or one byte longer.
    try expect(!base.matches(text[0 .. text.len - 1]));
    try expect(!header.Base.of(text[0 .. text.len - 1]).matches(text));
}

test "header: another version is said whatever follows, its sum unread" {
    var bytes = header.encode(header.Base.of("x"));
    bytes[7] = '9';
    bytes[header.len - 1] ^= 0xff;
    try expectEqual(.other_version, header.decode(&bytes));
    // But only once the bytes are long enough to be a header at all.
    try expectEqual(.torn, header.decode(bytes[0 .. header.len - 1]));
}

test "header: a magic cut short is torn, a wrong one however short is not a journal" {
    try expectEqual(.torn, header.decode("CACA"));
    try expectEqual(.torn, header.decode("CACAJNL"));
    try expectEqual(.not_journal, header.decode("CACAJNX"));
}

test "header: a whole journal is a header, then records to its end" {
    const gpa = std.testing.allocator;
    const record = @import("record.zig");
    const Change = @import("../buffer.zig").change.Change;
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    const base = header.Base.of("ab\n");
    try out.writer.writeAll(&header.encode(base));
    const sets = [_][]const Change{
        &.{.{ .start = 0, .end = 0, .text = "x" }},
        &.{.{ .start = 1, .end = 3, .text = "" }},
    };
    for (sets) |set| try record.encode(&out.writer, set);
    const bytes = out.written();
    try expectEqual(base, header.decode(bytes).base);
    var rest = bytes[header.len..];
    for (sets) |set| {
        const got = (try record.decode(gpa, rest)).record;
        defer gpa.free(got.changes);
        try std.testing.expectEqualStrings(set[0].text, got.changes[0].text);
        rest = rest[got.used..];
    }
    try expectEqual(.end, try record.decode(gpa, rest));
}

test "header random: bases of every size come back, and garbage is never a base" {
    const seed = 0x6261736573;
    var prng: std.Random.DefaultPrng = .init(seed);
    const r = prng.random();
    for (0..1000) |round| {
        errdefer std.debug.print("seed {x}, round {d}\n", .{ seed, round });
        const base: header.Base = .{ .len = r.int(u64), .hash = r.int(u64) };
        try expectEqual(base, header.decode(&header.encode(base)).base);
        // Random bytes after a right magic and version: the sum fails.
        var bytes: [header.len]u8 = undefined;
        r.bytes(&bytes);
        bytes[0..8].* = "CACAJNL1".*;
        try expectEqual(.torn, header.decode(&bytes));
    }
}
