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
