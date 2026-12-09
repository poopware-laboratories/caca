//! One change set as the journal writes it, and back. All numbers are
//! little-endian:
//!
//!     record := 'c' count:u32 change* sum:u32
//!     change := start:u64 end:u64 len:u32 text:[len]u8
//!
//! `sum` is the CRC-32 of every byte before it. A journal is untrusted
//! (another program, a damaged disk, an append a crash cut short): a
//! record that is short, wrongly tagged, out of order or fails its sum is
//! `torn`, and replaying stops there. Sizes are checked against the bytes
//! present before anything is allocated.

const std = @import("std");
const Change = @import("../buffer.zig").change.Change;

const tag = 'c';
const head_len = 1 + 4;
const change_head_len = 8 + 8 + 4;
const sum_len = 4;

/// The longest text one change may carry, in bytes.
pub const max_text = std.math.maxInt(u32);

/// The bytes `encode` writes for `changes`.
pub fn size(changes: []const Change) usize {
    var n: usize = head_len + sum_len;
    for (changes) |c| n += change_head_len + c.text.len;
    return n;
}

pub const EncodeError = std.Io.Writer.Error || error{ TextTooLong, TooManyChanges };

/// Writes `changes` as one record. Nothing is written when a text is
/// longer than `max_text` or there are more changes than a count holds.
pub fn encode(w: *std.Io.Writer, changes: []const Change) EncodeError!void {
    const count = std.math.cast(u32, changes.len) orelse return error.TooManyChanges;
    for (changes) |c| if (c.text.len > max_text) return error.TextTooLong;
    var sum: std.hash.Crc32 = .init();
    var head: [head_len]u8 = undefined;
    head[0] = tag;
    std.mem.writeInt(u32, head[1..5], count, .little);
    try put(w, &sum, &head);
    for (changes) |c| {
        var ch: [change_head_len]u8 = undefined;
        std.mem.writeInt(u64, ch[0..8], c.start, .little);
        std.mem.writeInt(u64, ch[8..16], c.end, .little);
        std.mem.writeInt(u32, ch[16..20], @intCast(c.text.len), .little);
        try put(w, &sum, &ch);
        try put(w, &sum, c.text);
    }
    var tail: [sum_len]u8 = undefined;
    std.mem.writeInt(u32, &tail, sum.final(), .little);
    try w.writeAll(&tail);
}

fn put(w: *std.Io.Writer, sum: *std.hash.Crc32, bytes: []const u8) std.Io.Writer.Error!void {
    sum.update(bytes);
    try w.writeAll(bytes);
}

pub const Next = union(enum) {
    /// No bytes left.
    end,
    /// The bytes left are not a whole, valid record.
    torn,
    record: Record,
};

pub const Record = struct {
    /// Owned by the caller; the texts borrow from the bytes decoded.
    changes: []Change,
    /// The bytes the record took; the next one starts after them.
    used: usize,
};

/// The record at the start of `bytes`.
pub fn decode(gpa: std.mem.Allocator, bytes: []const u8) error{OutOfMemory}!Next {
    if (bytes.len == 0) return .end;
    if (bytes.len < head_len + sum_len or bytes[0] != tag) return .torn;
    const count = std.mem.readInt(u32, bytes[1..5], .little);
    // Every change takes at least its head: a count the bytes cannot hold
    // is torn before any room is asked for.
    if (count > (bytes.len - head_len - sum_len) / change_head_len) return .torn;
    // Walk the sizes first, so the sum is checked before allocating.
    var at: usize = head_len;
    for (0..count) |_| {
        if (bytes.len - at < change_head_len + sum_len) return .torn;
        const start = std.mem.readInt(u64, bytes[at..][0..8], .little);
        const end = std.mem.readInt(u64, bytes[at + 8 ..][0..8], .little);
        if (start > end or end > std.math.maxInt(usize)) return .torn;
        const len = std.mem.readInt(u32, bytes[at + 16 ..][0..4], .little);
        at += change_head_len;
        if (bytes.len - at - sum_len < len) return .torn;
        at += len;
    }
    if (bytes.len - at < sum_len) return .torn;
    const want = std.mem.readInt(u32, bytes[at..][0..sum_len], .little);
    if (std.hash.Crc32.hash(bytes[0..at]) != want) return .torn;

    const changes = try gpa.alloc(Change, count);
    var pos: usize = head_len;
    for (changes) |*c| {
        const len = std.mem.readInt(u32, bytes[pos + 16 ..][0..4], .little);
        c.* = .{
            .start = @intCast(std.mem.readInt(u64, bytes[pos..][0..8], .little)),
            .end = @intCast(std.mem.readInt(u64, bytes[pos + 8 ..][0..8], .little)),
            .text = bytes[pos + change_head_len ..][0..len],
        };
        pos += change_head_len + len;
    }
    return .{ .record = .{ .changes = changes, .used = at + sum_len } };
}
