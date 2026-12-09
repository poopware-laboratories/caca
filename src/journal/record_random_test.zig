//! Tests for `record.zig` over random input from fixed seeds: change sets
//! of every shape come back as they went in, streams of records decode in
//! order, and bytes that are not a journal never crash the decoder.

const std = @import("std");
const record = @import("record.zig");
const Change = @import("../buffer.zig").change.Change;

const gpa = std.testing.allocator;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// A random change set of up to `most` changes, in order, with texts cut
/// from `pool`; the changes live in `buf`.
fn randomSet(r: std.Random, pool: []const u8, buf: []Change, most: usize) []Change {
    const n = r.uintAtMost(usize, @min(most, buf.len));
    var at: usize = r.uintAtMost(usize, 100);
    for (buf[0..n]) |*c| {
        const start = at + r.uintAtMost(usize, 50);
        const end = start + r.uintAtMost(usize, 20);
        const from = r.uintAtMost(usize, pool.len);
        const len = r.uintAtMost(usize, pool.len - from);
        c.* = .{ .start = start, .end = end, .text = pool[from..][0..len] };
        at = end;
    }
    return buf[0..n];
}

fn randomPool(r: std.Random, bytes: []u8) void {
    // Every byte value, not only text.
    r.bytes(bytes);
}

test "record random: change sets of every shape come back as they went in" {
    const seed = 0x6a6f75726e616c;
    var prng: std.Random.DefaultPrng = .init(seed);
    const r = prng.random();
    var pool: [300]u8 = undefined;
    randomPool(r, &pool);
    var buf: [40]Change = undefined;
    for (0..500) |round| {
        errdefer std.debug.print("seed {x}, round {d}\n", .{ seed, round });
        const set = randomSet(r, &pool, &buf, buf.len);
        var out: std.Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        try record.encode(&out.writer, set);
        try expectEqual(record.size(set), out.written().len);
        const got = (try record.decode(gpa, out.written())).record;
        defer gpa.free(got.changes);
        try expectEqual(out.written().len, got.used);
        try expectEqual(set.len, got.changes.len);
        for (set, got.changes) |w, g| {
            try expectEqual(w.start, g.start);
            try expectEqual(w.end, g.end);
            try expectEqualStrings(w.text, g.text);
        }
    }
}

test "record random: a stream of records decodes in order, its cut tail torn" {
    const seed = 0x73747265616d;
    var prng: std.Random.DefaultPrng = .init(seed);
    const r = prng.random();
    var pool: [200]u8 = undefined;
    randomPool(r, &pool);
    var sets: [30][8]Change = undefined;
    var lens: [30]usize = undefined;
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    for (&sets, &lens) |*s, *l| {
        const set = randomSet(r, &pool, s, s.len);
        l.* = set.len;
        try record.encode(&out.writer, set);
    }
    const whole = out.written();
    // Cut the stream at every tenth byte: every record wholly before the
    // cut decodes, then the rest is torn or, at a boundary, the end.
    var cut: usize = 0;
    while (cut <= whole.len) : (cut += 10) {
        errdefer std.debug.print("seed {x}, cut {d}\n", .{ seed, cut });
        var rest = whole[0..cut];
        var i: usize = 0;
        while (true) switch (try record.decode(gpa, rest)) {
            .end => break,
            .torn => {
                try expect(rest.len > 0);
                break;
            },
            .record => |got| {
                defer gpa.free(got.changes);
                try expectEqual(lens[i], got.changes.len);
                for (sets[i][0..lens[i]], got.changes) |w, g| try expectEqualStrings(w.text, g.text);
                rest = rest[got.used..];
                i += 1;
            },
        };
        try expect(i <= sets.len);
    }
}

test "record random: bytes that are not a journal are torn or a record, never a crash" {
    const seed = 0x676172626167;
    var prng: std.Random.DefaultPrng = .init(seed);
    const r = prng.random();
    var bytes: [256]u8 = undefined;
    for (0..2000) |round| {
        errdefer std.debug.print("seed {x}, round {d}\n", .{ seed, round });
        const n = r.uintAtMost(usize, bytes.len);
        r.bytes(bytes[0..n]);
        // Half the time with a plausible start: the tag and a small count.
        if (n >= 5 and r.boolean()) {
            bytes[0] = 'c';
            std.mem.writeInt(u32, bytes[1..5], r.uintAtMost(u32, 4), .little);
        }
        switch (try record.decode(gpa, bytes[0..n])) {
            .end => try expectEqual(0, n),
            .torn => {},
            .record => |got| {
                defer gpa.free(got.changes);
                try expect(got.used <= n);
                for (got.changes) |c| try expect(c.start <= c.end);
            },
        }
    }
}

test "record random: a writer that fails partway fails the encode" {
    var room: [12]u8 = undefined;
    var w: std.Io.Writer = .fixed(&room);
    const set = [_]Change{.{ .start = 0, .end = 0, .text = "longer than twelve bytes" }};
    try std.testing.expectError(error.WriteFailed, record.encode(&w, &set));
}

test "record random: more changes than a count holds are refused before writing" {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    // Only the length is looked at: the changes are never read.
    var one: [1]Change = .{.{ .start = 0, .end = 0, .text = "" }};
    const many = @as([*]const Change, &one)[0 .. @as(usize, std.math.maxInt(u32)) + 1];
    try std.testing.expectError(error.TooManyChanges, record.encode(&out.writer, many));
    try expectEqual(0, out.written().len);
}

test "record random: the size of a record is its heads, texts and sum" {
    try expectEqual(1 + 4 + 4, record.size(&.{}));
    try expectEqual(1 + 4 + 20 + 3 + 20 + 0 + 4, record.size(&.{
        .{ .start = 0, .end = 1, .text = "abc" },
        .{ .start = 2, .end = 2, .text = "" },
    }));
}
