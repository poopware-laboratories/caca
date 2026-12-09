//! Tests for `:b <name>`, which switches to a buffer by its path or
//! number, and `:bd`, which closes the current buffer.

const std = @import("std");
const Editor = @import("editor.zig").Editor;

const gpa = std.testing.allocator;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

fn typeKeys(ed: *Editor, keys: []const u8) !void {
    for (keys) |c| try ed.key(switch (c) {
        0x1b => .{ .code = .escape },
        '\r' => .{ .code = .enter },
        else => .char(c),
    });
}

fn expectCurrent(ed: *const Editor, index: usize, path: ?[]const u8, text: []const u8) !void {
    try expectEqual(index, ed.buffers.current);
    if (path) |p| try expectEqualStrings(p, ed.path.?) else try expectEqual(null, ed.path);
    try expectEqualStrings(text, ed.doc.text());
}

/// Types `:e <path>` and answers its load with `text`.
fn edit(ed: *Editor, path: []const u8, text: []const u8) !void {
    try typeKeys(ed, ":e ");
    try typeKeys(ed, path);
    try typeKeys(ed, "\r");
    ed.finishLoad(ed.takeRequest().?.load, try gpa.dupe(u8, text), .unknown);
}

/// An editor on `src/main.zig`, with `src/app.zig` and `README.md` open
/// after it; `README.md` is current.
fn three() !Editor {
    var ed: Editor = try .init(gpa, "src/main.zig", "main\n");
    errdefer ed.deinit();
    try edit(&ed, "src/app.zig", "app\n");
    try edit(&ed, "README.md", "readme\n");
    return ed;
}

test "buffer names: :b switches to the buffer with that path" {
    var ed = try three();
    defer ed.deinit();
    try typeKeys(&ed, ":b src/main.zig\r");
    try expectCurrent(&ed, 0, "src/main.zig", "main\n");
    try typeKeys(&ed, ":buffer src/app.zig\r");
    try expectCurrent(&ed, 1, "src/app.zig", "app\n");
    try expect(!ed.message.is_error);
}

test "buffer names: :b with a number switches to that buffer, counted from 1" {
    var ed = try three();
    defer ed.deinit();
    try typeKeys(&ed, ":b 1\r");
    try expectCurrent(&ed, 0, "src/main.zig", "main\n");
    try typeKeys(&ed, ":b 3\r");
    try expectCurrent(&ed, 2, "README.md", "readme\n");
    try typeKeys(&ed, ":b 4\r");
    try expectCurrent(&ed, 2, "README.md", "readme\n");
    try expectEqualStrings("no buffer matches \"4\"", ed.message.text());
    try typeKeys(&ed, ":b 0\r");
    try expectEqualStrings("no buffer matches \"0\"", ed.message.text());
}

test "buffer names: :b with part of a path switches when only one buffer has it" {
    var ed = try three();
    defer ed.deinit();
    try typeKeys(&ed, ":b main\r");
    try expectCurrent(&ed, 0, "src/main.zig", "main\n");
    try typeKeys(&ed, ":b READ\r");
    try expectCurrent(&ed, 2, "README.md", "readme\n");
}

test "buffer names: :b refuses a part of a path that several buffers have, or none" {
    var ed = try three();
    defer ed.deinit();
    try typeKeys(&ed, ":b .zig\r");
    try expectCurrent(&ed, 2, "README.md", "readme\n");
    try expect(ed.message.is_error);
    try expectEqualStrings("\".zig\" matches 2 buffers", ed.message.text());
    try typeKeys(&ed, ":b nothing\r");
    try expectEqualStrings("no buffer matches \"nothing\"", ed.message.text());
}

test "buffer names: an exact path wins over the paths that contain it" {
    var ed: Editor = try .init(gpa, "a.txt", "a\n");
    defer ed.deinit();
    try edit(&ed, "a.txt.bak", "bak\n");
    try typeKeys(&ed, ":b a.txt\r");
    try expectCurrent(&ed, 0, "a.txt", "a\n");
}

test "buffer names: a buffer without a file is reached by its number" {
    var ed: Editor = try .init(gpa, null, "");
    defer ed.deinit();
    try typeKeys(&ed, "inotes\x1b");
    try edit(&ed, "b.txt", "beta\n");
    try typeKeys(&ed, ":b 1\r");
    try expectCurrent(&ed, 0, null, "notes\n");
}

test "buffer names: no :b while the current buffer is being saved" {
    var ed = try three();
    defer ed.deinit();
    try typeKeys(&ed, "ix\x1b:w\r");
    const r = ed.takeRequest().?;
    try typeKeys(&ed, ":b 1\r");
    try expectEqualStrings("cannot switch buffers while a save is being written", ed.message.text());
    try expectEqual(2, ed.buffers.current);
    ed.finishSave(r.save, .unknown);
}

test "buffer names: :bd closes the current buffer and the next one takes its place" {
    var ed = try three();
    defer ed.deinit();
    try typeKeys(&ed, ":b 2\r:bd\r");
    try expectEqual(2, ed.bufferCount());
    try expectCurrent(&ed, 1, "README.md", "readme\n");
    try expectEqualStrings("src/main.zig", ed.buffer(0).path.?);
    try expect(!ed.message.is_error);
}

test "buffer names: :bd of the last buffer in order goes to the one before" {
    var ed = try three();
    defer ed.deinit();
    try typeKeys(&ed, ":bdelete\r");
    try expectEqual(2, ed.bufferCount());
    try expectCurrent(&ed, 1, "src/app.zig", "app\n");
    try typeKeys(&ed, ":bd\r");
    try expectCurrent(&ed, 0, "src/main.zig", "main\n");
}

test "buffer names: :bd of the only buffer leaves an empty one without a file" {
    var ed: Editor = try .init(gpa, "a.txt", "alpha\n");
    defer ed.deinit();
    try typeKeys(&ed, "jj:bd\r");
    try expectEqual(1, ed.bufferCount());
    try expectCurrent(&ed, 0, null, "\n");
    try expect(!ed.doc.isModified());
    try expectEqual(0, ed.doc.primary().cursor);
    // A file opened now takes its place.
    try edit(&ed, "b.txt", "beta\n");
    try expectEqual(1, ed.bufferCount());
    try expectCurrent(&ed, 0, "b.txt", "beta\n");
}

test "buffer names: :bd refuses unsaved changes, :bd! discards them" {
    var ed = try three();
    defer ed.deinit();
    try typeKeys(&ed, "ix\x1b:bd\r");
    try expectEqual(3, ed.bufferCount());
    try expectEqualStrings("unsaved changes; :bd! discards them", ed.message.text());
    try typeKeys(&ed, ":bd!\r");
    try expectEqual(2, ed.bufferCount());
    try expectCurrent(&ed, 1, "src/app.zig", "app\n");
    try expectEqualStrings("src/main.zig", ed.buffer(0).path.?);
}

test "buffer names: no :bd while the current buffer is being saved, forced or not" {
    var ed = try three();
    defer ed.deinit();
    try typeKeys(&ed, "ix\x1b:w\r");
    const r = ed.takeRequest().?;
    try typeKeys(&ed, ":bd!\r");
    try expectEqualStrings("cannot close a buffer while a save is being written", ed.message.text());
    try expectEqual(3, ed.bufferCount());
    ed.finishSave(r.save, .unknown);
    try typeKeys(&ed, ":bd\r");
    try expectEqual(2, ed.bufferCount());
}

test "buffer names: a :bd that runs out of memory leaves the buffers as they were" {
    try std.testing.checkAllAllocationFailures(gpa, struct {
        fn run(a: std.mem.Allocator) !void {
            var ed: Editor = try .init(a, "a.txt", "alpha\n");
            defer ed.deinit();
            try typeKeys(&ed, ":bd\r");
            // The editor reports running out of memory instead of failing.
            if (ed.path != null) {
                try expectCurrent(&ed, 0, "a.txt", "alpha\n");
                try expectEqualStrings("out of memory", ed.message.text());
                return error.OutOfMemory;
            }
            try expectCurrent(&ed, 0, null, "\n");
        }
    }.run, .{});
}
