//! Undo history: each edit is a revision holding its change set, the
//! text it replaced (from which undo works out the inverse) and the
//! selections before and after. Revisions with
//! the same group number (one insert session, say) undo as one step, so
//! only the first one's selections before and the last one's after are
//! kept (`History.push`).

const std = @import("std");
const buffer = @import("../buffer.zig");
const Change = buffer.Change;
const Selection = @import("selection.zig").Selection;

pub const Revision = struct {
    group: u64,
    changes: []Change,
    /// Empty unless this revision starts its group.
    before: []Selection,
    before_main: usize,
    /// Empty unless this revision is the newest of its group.
    after: []Selection,
    after_main: usize,
    /// Each change's added text, which `changes` point into, followed by
    /// the text it removed.
    storage: []u8,

    /// Fills `out` (`changes.len` long) with the change set that takes the
    /// new text back to the old one.
    pub fn inverseInto(self: *const Revision, out: []Change) void {
        std.debug.assert(out.len == self.changes.len);
        var at: usize = 0;
        var delta: isize = 0;
        for (self.changes, out) |c, *i| {
            at += c.text.len;
            const removed = self.storage[at..][0 .. c.end - c.start];
            at += removed.len;
            const new_start: usize = @intCast(@as(isize, @intCast(c.start)) + delta);
            i.* = .{ .start = new_start, .end = new_start + c.text.len, .text = removed };
            delta += @as(isize, @intCast(c.text.len)) - @as(isize, @intCast(removed.len));
        }
    }

    pub fn deinit(self: *Revision, gpa: std.mem.Allocator) void {
        gpa.free(self.changes);
        gpa.free(self.before);
        gpa.free(self.after);
        gpa.free(self.storage);
        self.* = undefined;
    }
};

/// Builds the revision for applying `changes` to `old`. Caller owns it
/// until it is passed to `History.push`.
pub fn makeRevision(
    gpa: std.mem.Allocator,
    old: []const u8,
    changes: []const Change,
    before: []const Selection,
    before_main: usize,
    after: []const Selection,
    after_main: usize,
    group: u64,
) error{OutOfMemory}!Revision {
    var size: usize = 0;
    for (changes) |c| size += c.text.len + (c.end - c.start);
    const storage = try gpa.alloc(u8, size);
    errdefer gpa.free(storage);
    const fwd = try gpa.alloc(Change, changes.len);
    errdefer gpa.free(fwd);
    const b = try gpa.dupe(Selection, before);
    errdefer gpa.free(b);
    const a = try gpa.dupe(Selection, after);
    var at: usize = 0;
    for (changes, fwd) |c, *f| {
        const added = storage[at..][0..c.text.len];
        @memcpy(added, c.text);
        at += added.len;
        @memcpy(storage[at..][0 .. c.end - c.start], old[c.start..c.end]);
        at += c.end - c.start;
        f.* = .{ .start = c.start, .end = c.end, .text = added };
    }
    return .{
        .group = group,
        .changes = fwd,
        .before = b,
        .before_main = before_main,
        .after = a,
        .after_main = after_main,
        .storage = storage,
    };
}

pub const History = struct {
    revisions: std.ArrayList(Revision) = .empty,
    /// `revisions[0..done]` are applied; the rest can be redone.
    done: usize = 0,

    pub fn deinit(self: *History, gpa: std.mem.Allocator) void {
        for (self.revisions.items) |*r| r.deinit(gpa);
        self.revisions.deinit(gpa);
        self.* = undefined;
    }

    /// Makes room for one `push`, which then cannot fail.
    pub fn reserve(self: *History, gpa: std.mem.Allocator) error{OutOfMemory}!void {
        try self.revisions.ensureUnusedCapacity(gpa, 1);
    }

    /// Records `rev` as the newest revision, dropping what could be redone.
    /// Needs a `reserve` first; takes ownership of `rev`. When `rev` joins
    /// the newest revision's group, the selections between the two are
    /// freed: a group is undone and redone whole, so only its first
    /// `before` and its last `after` are ever restored.
    pub fn push(self: *History, gpa: std.mem.Allocator, rev: Revision) void {
        for (self.revisions.items[self.done..]) |*old| old.deinit(gpa);
        self.revisions.shrinkRetainingCapacity(self.done);
        var new = rev;
        if (self.revisions.items.len > 0) {
            const prev = &self.revisions.items[self.done - 1];
            if (prev.group == new.group) {
                gpa.free(prev.after);
                prev.after = &.{};
                gpa.free(new.before);
                new.before = &.{};
            }
        }
        self.revisions.appendAssumeCapacity(new);
        self.done += 1;
    }

    /// The revisions the next undo reverts, oldest first, or empty.
    pub fn undoGroup(self: *const History) []const Revision {
        if (self.done == 0) return &.{};
        const group = self.revisions.items[self.done - 1].group;
        var start = self.done - 1;
        while (start > 0 and self.revisions.items[start - 1].group == group) start -= 1;
        return self.revisions.items[start..self.done];
    }

    /// The revisions the next redo applies, oldest first, or empty.
    pub fn redoGroup(self: *const History) []const Revision {
        if (self.done == self.revisions.items.len) return &.{};
        const group = self.revisions.items[self.done].group;
        var end = self.done + 1;
        while (end < self.revisions.items.len and self.revisions.items[end].group == group) end += 1;
        return self.revisions.items[self.done..end];
    }
};
