//! What starts a journal: the text its first change set applies to, as
//! a length and a hash, so a replay refuses a journal written against
//! other contents. Little-endian:
//!
//!     header := "CACAJNL1" len:u64 hash:u64 sum:u32
//!
//! The magic's last byte is the format's version. `hash` is XxHash64 of
//! the text with seed 0; `sum` is the CRC-32 of every byte before it.
//! The text is the document's, after `buffer.form` took off its file's
//! byte order mark and line ends.

const std = @import("std");

const magic = "CACAJNL";
const version = '1';
const sum_at = magic.len + 1 + 8 + 8;

/// The bytes a header takes; the records start after them.
pub const len = sum_at + 4;

/// The text a journal applies to.
pub const Base = struct {
    len: u64,
    hash: u64,

    pub fn of(text: []const u8) Base {
        return .{ .len = text.len, .hash = std.hash.XxHash64.hash(0, text) };
    }

    /// Whether `text` is the text this base was taken from, as far as a
    /// length and a 64-bit hash can tell.
    pub fn matches(self: Base, text: []const u8) bool {
        return std.meta.eql(self, of(text));
    }
};

pub fn encode(base: Base) [len]u8 {
    var bytes: [len]u8 = undefined;
    bytes[0..magic.len].* = magic.*;
    bytes[magic.len] = version;
    std.mem.writeInt(u64, bytes[magic.len + 1 ..][0..8], base.len, .little);
    std.mem.writeInt(u64, bytes[magic.len + 9 ..][0..8], base.hash, .little);
    std.mem.writeInt(u32, bytes[sum_at..][0..4], std.hash.Crc32.hash(bytes[0..sum_at]), .little);
    return bytes;
}

pub const Decoded = union(enum) {
    /// The bytes do not start as a journal does.
    not_journal,
    /// A journal of another version of the format, which this one cannot
    /// read.
    other_version,
    /// Too short, or damaged.
    torn,
    base: Base,
};

/// The header at the start of `bytes`; the records follow `len` bytes in.
pub fn decode(bytes: []const u8) Decoded {
    if (bytes.len < magic.len) return .torn;
    if (!std.mem.eql(u8, bytes[0..magic.len], magic)) return .not_journal;
    if (bytes.len < len) return .torn;
    if (bytes[magic.len] != version) return .other_version;
    const want = std.mem.readInt(u32, bytes[sum_at..][0..4], .little);
    if (std.hash.Crc32.hash(bytes[0..sum_at]) != want) return .torn;
    return .{ .base = .{
        .len = std.mem.readInt(u64, bytes[magic.len + 1 ..][0..8], .little),
        .hash = std.mem.readInt(u64, bytes[magic.len + 9 ..][0..8], .little),
    } };
}
