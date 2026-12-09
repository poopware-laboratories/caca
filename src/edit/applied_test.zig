//! Tests for `applied.zig` and the document keeping its applied change
//! sets: edits, undo and redo, in the order they were applied, so a
//! replay of them gives the document's text; and out of memory, which
//! loses the sets but never the edit.

const std = @import("std");
const Document = @import("document.zig").Document;
const Applied = @import("applied.zig").Applied;
const buffer = @import("../buffer.zig");
const Change = buffer.Change;

const gpa = std.testing.allocator;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// `base` with every set kept by `doc` applied in order; caller owns it.
fn replay(base: []const u8, applied: *const Applied) ![]u8 {
    var b: buffer.Buffer = try .init(gpa, base);
    defer b.deinit();
    for (applied.sets.items) |set| try b.apply(set.changes);
    return gpa.dupe(u8, b.bytes());
}

fn expectReplays(base: []const u8, doc: *const Document) !void {
    const got = try replay(base, &doc.applied.?);
    defer gpa.free(got);
    try expectEqualStrings(doc.text(), got);
}

test "applied: a document keeps no sets unless asked" {
    var doc: Document = try .init(gpa, "a\n");
    defer doc.deinit();
    try doc.edit(&.{.{ .start = 0, .end = 0, .text = "x" }}, &.{.at(0)}, 0);
    try expectEqual(null, doc.applied);
}

test "applied: an edit's set is kept, its text copied" {
    var doc: Document = try .init(gpa, "ab\n");
    defer doc.deinit();
    doc.keepApplied();
    var text = "XY".*;
    try doc.edit(&.{.{ .start = 1, .end = 2, .text = &text }}, &.{.at(1)}, 0);
    // The caller's bytes may change once the edit is made.
    text = "zz".*;
    const sets = doc.applied.?.sets.items;
    try expectEqual(1, sets.len);
    try expectEqual(1, sets[0].changes[0].start);
    try expectEqual(2, sets[0].changes[0].end);
    try expectEqualStrings("XY", sets[0].changes[0].text);
}

test "applied: selecting alone applies no set" {
    var doc: Document = try .init(gpa, "abc\n");
    defer doc.deinit();
    doc.keepApplied();
    try doc.edit(&.{}, &.{.at(2)}, 0);
    try doc.select(&.{.at(1)}, 0);
    try expectEqual(0, doc.applied.?.sets.items.len);
}

test "applied: undo keeps the inverse sets and redo the sets again, in order" {
    var doc: Document = try .init(gpa, "abc\n");
    defer doc.deinit();
    doc.keepApplied();
    try doc.edit(&.{.{ .start = 0, .end = 1, .text = "A" }}, &.{.at(0)}, 0);
    try doc.edit(&.{.{ .start = 3, .end = 3, .text = "!" }}, &.{.at(3)}, 0);
    try expect(try doc.undo());
    try expect(try doc.undo());
    try expectEqualStrings("abc\n", doc.text());
    try expect(try doc.redo());
    try expectEqualStrings("Abc\n", doc.text());
    // Two edits, two undos, one redo.
    try expectEqual(5, doc.applied.?.sets.items.len);
    try expectEqualStrings("", doc.applied.?.sets.items[2].changes[0].text);
    try expectEqualStrings("a", doc.applied.?.sets.items[3].changes[0].text);
    try expectReplays("abc\n", &doc);
}

test "applied: undoing a group of revisions keeps each, newest first" {
    var doc: Document = try .init(gpa, "\n");
    defer doc.deinit();
    doc.keepApplied();
    doc.beginSession();
    for ("xyz", 0..) |c, i| try doc.edit(&.{.{ .start = i, .end = i, .text = &.{c} }}, &.{.at(i + 1)}, 0);
    doc.endSession();
    try expectEqualStrings("xyz\n", doc.text());
    try expect(try doc.undo());
    try expectEqualStrings("\n", doc.text());
    // Three inserts, then their three inverses, z's first.
    const sets = doc.applied.?.sets.items;
    try expectEqual(6, sets.len);
    try expectEqual(2, sets[3].changes[0].start);
    try expectEqual(0, sets[5].changes[0].start);
    try expectReplays("\n", &doc);
    try expect(try doc.redo());
    try expectReplays("\n", &doc);
}

test "applied: taking the sets empties the document's list" {
    var doc: Document = try .init(gpa, "a\n");
    defer doc.deinit();
    doc.keepApplied();
    try doc.edit(&.{.{ .start = 0, .end = 0, .text = "x" }}, &.{.at(0)}, 0);
    doc.applied.?.clear(gpa);
    try expectEqual(0, doc.applied.?.sets.items.len);
    try doc.edit(&.{.{ .start = 0, .end = 0, .text = "y" }}, &.{.at(0)}, 0);
    try expectEqual(1, doc.applied.?.sets.items.len);
    // Replayed from the text the first set left: "xa\n".
    try expectReplays("xa\n", &doc);
}

test "applied random: edits, undos and redos replay to the document's text" {
    const seed = 0x6170706c696564;
    var prng: std.Random.DefaultPrng = .init(seed);
    const r = prng.random();
    const base = "one\ntwo\nthree\n";
    var doc: Document = try .init(gpa, base);
    defer doc.deinit();
    doc.keepApplied();
    const words = [_][]const u8{ "", "a", "bc", "\n", "long insertion\n", "é" };
    for (0..400) |round| {
        errdefer std.debug.print("seed {x}, round {d}\n", .{ seed, round });
        switch (r.uintLessThan(u8, 10)) {
            0...1 => _ = try doc.undo(),
            2 => _ = try doc.redo(),
            3 => doc.beginSession(),
            4 => doc.endSession(),
            else => {
                // The final newline stays: a buffer always ends in one.
                const last = doc.text().len - 1;
                const a = r.uintAtMost(usize, last);
                const b = a + r.uintAtMost(usize, @min(3, last - a));
                const word = words[r.uintLessThan(usize, words.len)];
                try doc.edit(&.{.{ .start = a, .end = b, .text = word }}, &.{.at(a)}, 0);
            },
        }
        try expectReplays(base, &doc);
    }
}

test "applied: out of memory at any allocation fails the edit whole, or makes it and loses the sets" {
    var lost_once = false;
    var fail_at: usize = 0;
    while (true) : (fail_at += 1) {
        errdefer std.debug.print("failing allocation {d}\n", .{fail_at});
        var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = std.math.maxInt(usize) });
        var doc: Document = try .init(failing.allocator(), "abc\n");
        defer doc.deinit();
        doc.keepApplied();
        failing.fail_index = failing.alloc_index + fail_at;
        const set = [_]Change{ .{ .start = 0, .end = 1, .text = "A" }, .{ .start = 2, .end = 3, .text = "C" } };
        doc.edit(&set, &.{.at(0)}, 0) catch |e| {
            // A failed edit changes nothing, the sets kept included.
            try expectEqual(error.OutOfMemory, e);
            try expectEqualStrings("abc\n", doc.text());
            try expectEqual(0, doc.applied.?.sets.items.len);
            try expect(!doc.applied.?.lost);
            continue;
        };
        try expectEqualStrings("AbC\n", doc.text());
        if (doc.applied.?.lost) {
            // The edit was made; its set was not kept, nor anything after.
            lost_once = true;
            try expectEqual(0, doc.applied.?.sets.items.len);
            continue;
        }
        // Nothing failed: every allocation has been tried.
        try expectEqual(1, doc.applied.?.sets.items.len);
        try expectReplays("abc\n", &doc);
        break;
    }
    try expect(lost_once);
}

test "applied: undo out of memory changes nothing, or undoes and loses the sets" {
    var lost_once = false;
    var fail_at: usize = 0;
    while (true) : (fail_at += 1) {
        errdefer std.debug.print("failing allocation {d}\n", .{fail_at});
        var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = std.math.maxInt(usize) });
        var doc: Document = try .init(failing.allocator(), "abc\n");
        defer doc.deinit();
        doc.keepApplied();
        try doc.edit(&.{.{ .start = 1, .end = 2, .text = "XY" }}, &.{.at(1)}, 0);
        failing.fail_index = failing.alloc_index + fail_at;
        _ = doc.undo() catch |e| {
            try expectEqual(error.OutOfMemory, e);
            try expectEqualStrings("aXYc\n", doc.text());
            try expectEqual(1, doc.applied.?.sets.items.len);
            continue;
        };
        try expectEqualStrings("abc\n", doc.text());
        if (doc.applied.?.lost) {
            lost_once = true;
            continue;
        }
        try expectEqual(2, doc.applied.?.sets.items.len);
        try expectReplays("abc\n", &doc);
        break;
    }
    try expect(lost_once);
}

test "applied: once lost, nothing more is kept, since a replay could not pick up again" {
    var a: Applied = .{ .lost = true };
    defer a.deinit(gpa);
    a.add(gpa, &.{.{ .start = 0, .end = 0, .text = "x" }});
    try expectEqual(0, a.sets.items.len);
}
