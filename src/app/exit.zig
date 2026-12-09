//! The editor's exit codes. Scripts depend on them; never renumber one.

const std = @import("std");

pub const Code = enum(u8) {
    ok = 0,
    /// The command was valid but could not be carried out.
    failure = 1,
    /// The command line was wrong; the usage text was printed.
    usage = 2,
    /// The editor died by a signal it could not catch: 128 plus the
    /// signal's number, as a shell reports it (`supervise.zig`).
    _,
};

test "exit codes keep their numbers" {
    try std.testing.expectEqual(0, @backingInt(Code.ok));
    try std.testing.expectEqual(1, @backingInt(Code.failure));
    try std.testing.expectEqual(2, @backingInt(Code.usage));
}

test "a death by a signal is 128 plus its number, past the named codes" {
    const killed: Code = @fromBackingInt(128 + 9);
    try std.testing.expectEqual(137, @backingInt(killed));
    try std.testing.expect(killed != .ok and killed != .failure and killed != .usage);
}
