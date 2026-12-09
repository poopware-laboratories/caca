//! A journal replayed: its change sets applied in order to the text it
//! starts from, which a replay checks first, refusing any other. The
//! first record that is torn, or whose changes do not fit the text made
//! so far (out of bounds or order, the final newline taken, the text
//! grown past a limit), ends it: what came before still applies.

const std = @import("std");
const header = @import("header.zig");
const record = @import("record.zig");
const change = @import("../buffer.zig").change;

pub const Outcome = union(enum) {
    /// The bytes do not start as a journal does.
    not_journal,
    /// A journal of a version this one cannot read.
    other_version,
    /// Cut short inside its header.
    torn,
    /// Written against other contents than the text given.
    other_text,
    replayed: Replayed,
};

pub const Replayed = struct {
    /// The text with the sets applied; owned by the caller.
    text: []u8,
    /// How many change sets applied.
    sets: usize,
    /// Bytes were left that could not be applied: the replay stopped
    /// before the journal's end.
    rest: bool,
};

/// Applies the journal `bytes` to `text`, keeping the result at most
/// `max_len` bytes long.
pub fn replay(gpa: std.mem.Allocator, bytes: []const u8, text: []const u8, max_len: usize) error{OutOfMemory}!Outcome {
    const base = switch (header.decode(bytes)) {
        .not_journal => return .not_journal,
        .other_version => return .other_version,
        .torn => return .torn,
        .base => |b| b,
    };
    if (!base.matches(text)) return .other_text;
    var made = try gpa.dupe(u8, text);
    errdefer gpa.free(made);
    var rest = bytes[header.len..];
    var sets: usize = 0;
    while (true) {
        const r = switch (try record.decode(gpa, rest)) {
            .end => break,
            .torn => break,
            .record => |r| r,
        };
        defer gpa.free(r.changes);
        made = (try applied(gpa, made, r.changes, max_len)) orelse break;
        rest = rest[r.used..];
        sets += 1;
    }
    return .{ .replayed = .{ .text = made, .sets = sets, .rest = rest.len > 0 } };
}

/// `old` with `changes` applied, freeing `old`; null, `old` kept, when
/// they do not fit it.
fn applied(gpa: std.mem.Allocator, old: []u8, changes: []const change.Change, max_len: usize) error{OutOfMemory}!?[]u8 {
    change.validate(changes, old.len) catch return null;
    const n = change.newLen(changes, old.len);
    if (n > max_len) return null;
    const new = try gpa.alloc(u8, n);
    change.applyInto(changes, old, new);
    if (n == 0 or new[n - 1] != '\n') {
        gpa.free(new);
        return null;
    }
    gpa.free(old);
    return new;
}
