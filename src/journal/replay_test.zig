//! Tests for `replay.zig`: a journal's change sets applied to the text it
//! starts from, refused for any other text, and stopped at the first
//! record that is torn or does not apply.

const std = @import("std");
const replay = @import("replay.zig");
const header = @import("header.zig");
const record = @import("record.zig");
const buffer = @import("../buffer.zig");
const Change = buffer.Change;

const gpa = std.testing.allocator;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const big = 1 << 20;

/// A journal starting from `base` holding `sets`; caller owns it.
fn journal(base: []const u8, sets: []const []const Change) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    try out.writer.writeAll(&header.encode(.of(base)));
    for (sets) |set| try record.encode(&out.writer, set);
    return out.toOwnedSlice();
}

fn expectReplayed(got: replay.Outcome, text: []const u8, sets: usize, rest: bool) !void {
    const r = got.replayed;
    defer gpa.free(r.text);
    try expectEqualStrings(text, r.text);
    try expectEqual(sets, r.sets);
    try expectEqual(rest, r.rest);
}

const ins_x = [_]Change{.{ .start = 0, .end = 0, .text = "x" }};
const del_b = [_]Change{.{ .start = 2, .end = 3, .text = "" }};

test "replay: every change set, in order, on the text it starts from" {
    const bytes = try journal("abc\n", &.{ &ins_x, &del_b });
    defer gpa.free(bytes);
    // `del_b` applies to "xabc\n": it takes the `b`.
    try expectReplayed(try replay.replay(gpa, bytes, "abc\n", big), "xac\n", 2, false);
}

test "replay: a change set of several changes applies in one pass" {
    const two = [_]Change{ .{ .start = 0, .end = 1, .text = "A" }, .{ .start = 2, .end = 3, .text = "CC" } };
    const bytes = try journal("abc\n", &.{&two});
    defer gpa.free(bytes);
    try expectReplayed(try replay.replay(gpa, bytes, "abc\n", big), "AbCC\n", 1, false);
}

test "replay: insertions at one offset apply in the order they were made" {
    const two = [_]Change{ .{ .start = 1, .end = 1, .text = "1" }, .{ .start = 1, .end = 1, .text = "2" } };
    const bytes = try journal("abc\n", &.{&two});
    defer gpa.free(bytes);
    try expectReplayed(try replay.replay(gpa, bytes, "abc\n", big), "a12bc\n", 1, false);
}

test "replay: a change set of no changes counts and changes nothing" {
    const bytes = try journal("abc\n", &.{ &.{}, &ins_x });
    defer gpa.free(bytes);
    try expectReplayed(try replay.replay(gpa, bytes, "abc\n", big), "xabc\n", 2, false);
}

test "replay: a header alone gives the text as it is" {
    const bytes = try journal("abc\n", &.{});
    defer gpa.free(bytes);
    try expectReplayed(try replay.replay(gpa, bytes, "abc\n", big), "abc\n", 0, false);
}

test "replay: refused for any other text, of the same length too" {
    const bytes = try journal("abc\n", &.{&ins_x});
    defer gpa.free(bytes);
    try expectEqual(.other_text, try replay.replay(gpa, bytes, "abd\n", big));
    try expectEqual(.other_text, try replay.replay(gpa, bytes, "abc\n\n", big));
    try expectEqual(.other_text, try replay.replay(gpa, bytes, "", big));
}

test "replay: what is not a journal, or of another version, is said" {
    try expectEqual(.not_journal, try replay.replay(gpa, "left by something else", "abc\n", big));
    var other = header.encode(.of("abc\n"));
    other[7] = '2';
    try expectEqual(.other_version, try replay.replay(gpa, &other, "abc\n", big));
    // Too short to tell, or cut inside the header.
    try expectEqual(.torn, try replay.replay(gpa, "CAC", "abc\n", big));
    const whole = header.encode(.of("abc\n"));
    try expectEqual(.torn, try replay.replay(gpa, whole[0 .. whole.len - 1], "abc\n", big));
    try expectEqual(.torn, try replay.replay(gpa, "", "abc\n", big));
}

test "replay: a record cut short ends it, after the whole ones" {
    const bytes = try journal("abc\n", &.{ &ins_x, &del_b });
    defer gpa.free(bytes);
    try expectReplayed(try replay.replay(gpa, bytes[0 .. bytes.len - 1], "abc\n", big), "xabc\n", 1, true);
    const first_end = header.len + record.size(&ins_x);
    // Cut right after a record: nothing is left over.
    try expectReplayed(try replay.replay(gpa, bytes[0..first_end], "abc\n", big), "xabc\n", 1, false);
    try expectReplayed(try replay.replay(gpa, bytes[0 .. first_end + 1], "abc\n", big), "xabc\n", 1, true);
}

test "replay: a damaged record ends it, and nothing after it applies" {
    const bytes = try journal("abc\n", &.{ &ins_x, &del_b, &ins_x });
    defer gpa.free(bytes);
    // A byte of the second record's text changed: its sum fails.
    bytes[header.len + record.size(&ins_x) + 1] ^= 0xff;
    try expectReplayed(try replay.replay(gpa, bytes, "abc\n", big), "xabc\n", 1, true);
}

test "replay: a change set that does not fit the text ends it" {
    const past = [_]Change{.{ .start = 3, .end = 9, .text = "" }};
    const backwards = [_]Change{ .{ .start = 2, .end = 3, .text = "" }, .{ .start = 0, .end = 1, .text = "" } };
    for ([_][]const Change{ &past, &backwards }) |bad| {
        const bytes = try journal("abc\n", &.{ &ins_x, bad, &ins_x });
        defer gpa.free(bytes);
        try expectReplayed(try replay.replay(gpa, bytes, "abc\n", big), "xabc\n", 1, true);
    }
}

test "replay: a change set that would take the final newline ends it" {
    const last = [_]Change{.{ .start = 4, .end = 5, .text = "" }};
    const bytes = try journal("abc\n", &.{ &ins_x, &last });
    defer gpa.free(bytes);
    try expectReplayed(try replay.replay(gpa, bytes, "abc\n", big), "xabc\n", 1, true);
}

test "replay: a text past the largest asked for ends it, one at the limit does not" {
    const bytes = try journal("abc\n", &.{ &ins_x, &ins_x });
    defer gpa.free(bytes);
    try expectReplayed(try replay.replay(gpa, bytes, "abc\n", 6), "xxabc\n", 2, false);
    try expectReplayed(try replay.replay(gpa, bytes, "abc\n", 5), "xabc\n", 1, true);
}

test "replay: leaks nothing when memory runs short" {
    const bytes = try journal("abc\n", &.{ &ins_x, &del_b, &ins_x });
    defer gpa.free(bytes);
    const Run = struct {
        fn run(a: std.mem.Allocator, b: []const u8) !void {
            const got = try replay.replay(a, b, "abc\n", big);
            a.free(got.replayed.text);
        }
    };
    try std.testing.checkAllAllocationFailures(gpa, Run.run, .{bytes});
}

test "replay: random change sets replay to the text a buffer made of them" {
    const seed = 0x6a6e6c;
    errdefer std.debug.print("seed {x}\n", .{seed});
    var prng: std.Random.DefaultPrng = .init(seed);
    const rand = prng.random();
    for (0..50) |_| {
        const base = "the quick brown fox\njumps\n";
        var b: buffer.Buffer = try .init(gpa, base);
        defer b.deinit();
        var out: std.Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        try out.writer.writeAll(&header.encode(.of(base)));
        const n_sets = rand.uintAtMost(usize, 12);
        for (0..n_sets) |_| {
            // Up to three changes, sorted, never touching the final newline.
            var changes: [3]Change = undefined;
            var at: usize = 0;
            var count: usize = 0;
            const limit = b.len() - 1;
            while (count < 3 and at <= limit) : (count += 1) {
                const start = at + rand.uintAtMost(usize, limit - at);
                const end = start + rand.uintAtMost(usize, @min(3, limit - start));
                const texts = [_][]const u8{ "", "z", "\n", "é", "word " };
                changes[count] = .{ .start = start, .end = end, .text = texts[rand.uintLessThan(usize, texts.len)] };
                at = end + 1;
            }
            try b.apply(changes[0..count]);
            try record.encode(&out.writer, changes[0..count]);
        }
        try expectReplayed(try replay.replay(gpa, out.written(), base, big), b.bytes(), n_sets, false);
    }
}
