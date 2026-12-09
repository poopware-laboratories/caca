//! Tests for `file.loadUntil`: a load read in steps, stopped between them
//! when asked, and the same bytes and limits as a load that is not.

const std = @import("std");
const file = @import("file.zig");
const reason = @import("reason.zig");

const gpa = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

const Flag = std.atomic.Value(bool);

/// `n` bytes counting 0 to 250 over and over, so a step read twice or
/// skipped shows.
fn pattern(n: usize) ![]u8 {
    const bytes = try gpa.alloc(u8, n);
    for (bytes, 0..) |*b, i| b.* = @intCast(i % 251);
    return bytes;
}

test "file stop: a load asked to stop reads nothing and says so" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = "text\n" });
    var stop: Flag = .init(true);
    try expectError(error.Stopped, file.loadUntil(io, gpa, tmp.dir, "f", file.max_file, &stop));
}

test "file stop: a missing file is new, stopped or not: there was nothing to read" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var stop: Flag = .init(true);
    try expectEqual(null, try file.loadUntil(io, gpa, tmp.dir, "new", file.max_file, &stop));
}

test "file stop: a file of several steps loads whole, every byte in place" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    for ([_]usize{ file.load_step - 1, file.load_step, file.load_step + 1, 2 * file.load_step + 7 }) |n| {
        const data = try pattern(n);
        defer gpa.free(data);
        try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = data });
        var stop: Flag = .init(false);
        const got = (try file.loadUntil(io, gpa, tmp.dir, "f", file.max_file, &stop)).?;
        defer gpa.free(got);
        try expect(std.mem.eql(u8, data, got));
    }
}

test "file stop: the limit holds across steps, at it and one past it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const data = try pattern(file.load_step + 1);
    defer gpa.free(data);
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = data });
    var stop: Flag = .init(false);
    try expectError(error.FileTooBig, file.loadUntil(io, gpa, tmp.dir, "f", file.load_step, &stop));
    const got = (try file.loadUntil(io, gpa, tmp.dir, "f", file.load_step + 1, &stop)).?;
    defer gpa.free(got);
    try expectEqual(file.load_step + 1, got.len);
}

fn loadAll(a: std.mem.Allocator, dir: std.Io.Dir) !void {
    var stop: Flag = .init(false);
    const got = (try file.loadUntil(io, a, dir, "f", file.max_file, &stop)).?;
    a.free(got);
}

test "file stop: a load out of memory at any step frees what it read" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const data = try pattern(file.load_step + 3);
    defer gpa.free(data);
    try tmp.dir.writeFile(io, .{ .sub_path = "f", .data = data });
    try std.testing.checkAllAllocationFailures(gpa, loadAll, .{tmp.dir});
}

test "file stop: a stopped load is said in words" {
    try std.testing.expectEqualStrings("the read was stopped", reason.describe(error.Stopped));
}
