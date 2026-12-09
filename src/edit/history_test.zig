//! Tests for `History`: which selections a revision keeps once it is
//! pushed, since undo and redo only restore those at a group's edges.

const std = @import("std");
const history = @import("history.zig");
const Selection = @import("selection.zig").Selection;

const History = history.History;
const gpa = std.testing.allocator;
const expectEqual = std.testing.expectEqual;

/// A revision inserting "x" at 0 in group `group`, with `before` and
/// `after` one selection each.
fn revision(group: u64, before: usize, after: usize) !history.Revision {
    return history.makeRevision(gpa, "ab\n", &.{.{ .start = 0, .end = 0, .text = "x" }}, &.{.at(before)}, 0, &.{.at(after)}, 0, group);
}

fn push(h: *History, rev: history.Revision) !void {
    var owned = rev;
    errdefer owned.deinit(gpa);
    try h.reserve(gpa);
    h.push(gpa, owned);
}

test "history: a group keeps only the selections at its edges" {
    var h: History = .{};
    defer h.deinit(gpa);
    try push(&h, try revision(1, 0, 1));
    try push(&h, try revision(1, 1, 2));
    try push(&h, try revision(1, 2, 3));
    const revs = h.undoGroup();
    try expectEqual(3, revs.len);
    try expectEqual(0, revs[0].before[0].cursor);
    try expectEqual(0, revs[0].after.len);
    try expectEqual(0, revs[1].before.len);
    try expectEqual(0, revs[1].after.len);
    try expectEqual(0, revs[2].before.len);
    try expectEqual(3, revs[2].after[0].cursor);
}

test "history: revisions of different groups keep all their selections" {
    var h: History = .{};
    defer h.deinit(gpa);
    try push(&h, try revision(1, 0, 1));
    try push(&h, try revision(2, 1, 2));
    try expectEqual(1, h.revisions.items[0].before.len);
    try expectEqual(1, h.revisions.items[0].after.len);
    try expectEqual(1, h.revisions.items[1].before.len);
    try expectEqual(1, h.revisions.items[1].after.len);
}

test "history: a group pushed again after it was undone keeps its first selections" {
    var h: History = .{};
    defer h.deinit(gpa);
    try push(&h, try revision(1, 0, 1));
    try push(&h, try revision(1, 1, 2));
    h.done -= h.undoGroup().len;
    try push(&h, try revision(1, 5, 6));
    try expectEqual(1, h.revisions.items.len);
    try expectEqual(5, h.revisions.items[0].before[0].cursor);
    try expectEqual(6, h.revisions.items[0].after[0].cursor);
}

test "history: the group before a dropped redo keeps its last selections" {
    var h: History = .{};
    defer h.deinit(gpa);
    try push(&h, try revision(1, 0, 1));
    try push(&h, try revision(2, 1, 2));
    h.done -= h.undoGroup().len;
    try push(&h, try revision(3, 1, 7));
    try expectEqual(1, h.revisions.items[0].after[0].cursor);
    try expectEqual(1, h.revisions.items[1].before[0].cursor);
}

/// Applies `changes` to `old`; caller owns the result.
fn applied(old: []const u8, changes: []const @import("../buffer.zig").Change) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var at: usize = 0;
    for (changes) |c| {
        try out.appendSlice(gpa, old[at..c.start]);
        try out.appendSlice(gpa, c.text);
        at = c.end;
    }
    try out.appendSlice(gpa, old[at..]);
    return out.toOwnedSlice(gpa);
}

test "history: the inverse of a revision maps each change back" {
    var rev = try history.makeRevision(gpa, "abcdef\n", &.{
        .{ .start = 0, .end = 1, .text = "XY" },
        .{ .start = 3, .end = 5, .text = "" },
        .{ .start = 6, .end = 6, .text = "!" },
    }, &.{.at(0)}, 0, &.{.at(0)}, 0, 1);
    defer rev.deinit(gpa);
    var inv: [3]@import("../buffer.zig").Change = undefined;
    rev.inverseInto(&inv);
    try expectEqual(0, inv[0].start);
    try expectEqual(2, inv[0].end);
    try std.testing.expectEqualStrings("a", inv[0].text);
    try expectEqual(4, inv[1].start);
    try expectEqual(4, inv[1].end);
    try std.testing.expectEqualStrings("de", inv[1].text);
    try expectEqual(5, inv[2].start);
    try expectEqual(6, inv[2].end);
    try std.testing.expectEqualStrings("", inv[2].text);
}

test "history: applying a revision then its inverse gives the old text back" {
    const old = "one two three four\n";
    const changes = [_]@import("../buffer.zig").Change{
        .{ .start = 0, .end = 0, .text = ">>" },
        .{ .start = 4, .end = 7, .text = "2" },
        .{ .start = 8, .end = 13, .text = "THREE AND A HALF" },
        .{ .start = 18, .end = 18, .text = "" },
    };
    var rev = try history.makeRevision(gpa, old, &changes, &.{.at(0)}, 0, &.{.at(0)}, 0, 1);
    defer rev.deinit(gpa);
    const new = try applied(old, rev.changes);
    defer gpa.free(new);
    try std.testing.expectEqualStrings(">>one 2 THREE AND A HALF four\n", new);
    var inv: [changes.len]@import("../buffer.zig").Change = undefined;
    rev.inverseInto(&inv);
    const back = try applied(new, &inv);
    defer gpa.free(back);
    try std.testing.expectEqualStrings(old, back);
}

test "history: a random change set followed by its inverse gives the old text back" {
    const seed = 0x5eed_0f_1e7e;
    var prng: std.Random.DefaultPrng = .init(seed);
    const random = prng.random();
    const Change = @import("../buffer.zig").Change;
    for (0..500) |round| {
        var old_buf: [48]u8 = undefined;
        const old = old_buf[0..random.uintAtMost(usize, old_buf.len)];
        for (old) |*b| b.* = 'a' + random.uintLessThan(u8, 26);
        var changes: [8]Change = undefined;
        var count: usize = 0;
        var at: usize = 0;
        while (count < changes.len and at <= old.len and random.boolean()) : (count += 1) {
            const start = at + random.uintAtMost(usize, old.len - at);
            const end = start + random.uintAtMost(usize, old.len - start);
            const len = random.uintAtMost(usize, 5);
            changes[count] = .{ .start = start, .end = end, .text = "WXYZV"[0..len] };
            at = end;
        }
        var rev = try history.makeRevision(gpa, old, changes[0..count], &.{.at(0)}, 0, &.{.at(0)}, 0, 1);
        defer rev.deinit(gpa);
        const new = try applied(old, rev.changes);
        defer gpa.free(new);
        var inv: [8]Change = undefined;
        rev.inverseInto(inv[0..count]);
        const back = try applied(new, inv[0..count]);
        defer gpa.free(back);
        std.testing.expectEqualStrings(old, back) catch |err| {
            std.debug.print("seed 0x{x}, round {d}\n", .{ seed, round });
            return err;
        };
    }
}
