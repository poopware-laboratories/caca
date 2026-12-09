//! The change sets applied to a document, kept in the order they were
//! applied (edits, undos as their inverses, redos) until the shell takes
//! them, as the crash journal does. Each set is an owned copy. Out of
//! memory never fails the edit that applied a set: the sets are dropped
//! and `lost` set instead, and nothing is kept after that, since a replay
//! could not pick up again.

const std = @import("std");
const Change = @import("../buffer.zig").Change;

pub const Set = struct {
    /// Owned, with their texts.
    changes: []Change,
    /// The texts of `changes`, one after another; owned.
    bytes: []u8,
};

pub const Applied = struct {
    sets: std.ArrayList(Set) = .empty,
    /// A set could not be kept: the sets from then on are missing.
    lost: bool = false,

    /// Keeps a copy of `changes`, unless sets were lost.
    pub fn add(self: *Applied, gpa: std.mem.Allocator, changes: []const Change) void {
        if (self.lost) return;
        self.copy(gpa, changes) catch {
            self.clear(gpa);
            self.lost = true;
        };
    }

    fn copy(self: *Applied, gpa: std.mem.Allocator, changes: []const Change) error{OutOfMemory}!void {
        try self.sets.ensureUnusedCapacity(gpa, 1);
        var total: usize = 0;
        for (changes) |c| total += c.text.len;
        const bytes = try gpa.alloc(u8, total);
        errdefer gpa.free(bytes);
        const copied = try gpa.alloc(Change, changes.len);
        var at: usize = 0;
        for (copied, changes) |*to, from| {
            @memcpy(bytes[at..][0..from.text.len], from.text);
            to.* = .{ .start = from.start, .end = from.end, .text = bytes[at..][0..from.text.len] };
            at += from.text.len;
        }
        self.sets.appendAssumeCapacity(.{ .changes = copied, .bytes = bytes });
    }

    /// Frees the sets kept, once taken.
    pub fn clear(self: *Applied, gpa: std.mem.Allocator) void {
        for (self.sets.items) |set| {
            gpa.free(set.changes);
            gpa.free(set.bytes);
        }
        self.sets.clearRetainingCapacity();
    }

    pub fn deinit(self: *Applied, gpa: std.mem.Allocator) void {
        self.clear(gpa);
        self.sets.deinit(gpa);
        self.* = undefined;
    }
};
