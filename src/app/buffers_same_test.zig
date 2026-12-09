//! Tests that `:e` and `:b` find a buffer already open on the same file
//! when its path is spelled another way (`./a` for `a`), or names it
//! through a link (the file read has the same stamp as the open one).

const std = @import("std");
const fs = @import("../fs.zig");
const buffers = @import("buffers.zig");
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

fn stamp(inode: u64, size: u64, ns: i96) fs.disk.Disk {
    return .{ .stamp = .{ .inode = inode, .size = size, .mtime = .{ .nanoseconds = ns } } };
}

/// An editor on `src/a.zig`, as read with stamp (1, 2, 3), with `b.zig`
/// open after it and current.
fn two() !Editor {
    var ed: Editor = try .init(gpa, "src/a.zig", "a\n");
    errdefer ed.deinit();
    ed.disk = stamp(1, 2, 3);
    try typeKeys(&ed, ":e b.zig\r");
    ed.finishLoad(ed.takeRequest().?.load, try gpa.dupe(u8, "b\n"), stamp(7, 2, 3));
    return ed;
}

test "same file: paths spelled with . components and doubled slashes are the same" {
    try expect(buffers.samePath("a", "./a"));
    try expect(buffers.samePath("src/a.zig", "./src//./a.zig"));
    try expect(buffers.samePath("/tmp/a", "///tmp//./a"));
    try expect(buffers.samePath("a", "a"));
}

test "same file: paths that may name other files are not the same" {
    // A relative path and an absolute one, and `..`, which a link to a
    // directory makes lead elsewhere, wait for the stamp of the file read.
    try expect(!buffers.samePath("a", "/a"));
    try expect(!buffers.samePath("src/a", "x/../src/a"));
    try expect(!buffers.samePath("a", "b"));
    try expect(!buffers.samePath("a", "a/b"));
    try expect(!buffers.samePath("ab", "a/b"));
    // A trailing slash or dot names a directory, never the file `a`.
    try expect(!buffers.samePath("a", "a/"));
    try expect(!buffers.samePath("a", "a/."));
    try expect(buffers.samePath("a/", "./a/."));
    try expect(!buffers.samePath("", "."));
    // Exactly two leading slashes may name another root (POSIX).
    try expect(!buffers.samePath("/a", "//a"));
    try expect(buffers.samePath("//a", "//./a"));
}

test "same file: :e with a path spelled another way switches without reading" {
    var ed = try two();
    defer ed.deinit();
    try typeKeys(&ed, ":e ./src//a.zig\r");
    try expectEqual(null, ed.takeRequest());
    try expectEqual(0, ed.buffers.current);
    try expectEqualStrings("src/a.zig", ed.path.?);
    try expectEqual(2, ed.bufferCount());
}

test "same file: :b with a path spelled another way switches" {
    var ed = try two();
    defer ed.deinit();
    try typeKeys(&ed, ":b ./src/a.zig\r");
    try expectEqual(0, ed.buffers.current);
    try typeKeys(&ed, ":b ./b.zig\r");
    try expectEqual(1, ed.buffers.current);
}

test "same file: :e of the current file spelled another way reloads it" {
    var ed = try two();
    defer ed.deinit();
    try typeKeys(&ed, "d:e ./b.zig\r");
    // Unsaved changes refuse the reload, as for `:e b.zig`.
    try expectEqual(null, ed.takeRequest());
    try expect(ed.message.is_error);
    try typeKeys(&ed, ":e! ./b.zig\r");
    const path = ed.takeRequest().?.load;
    try expectEqualStrings("./b.zig", path);
    ed.finishLoad(path, try gpa.dupe(u8, "new\n"), stamp(7, 4, 5));
    try expectEqual(2, ed.bufferCount());
    try expectEqualStrings("new\n", ed.doc.text());
    // The buffer keeps the name it had.
    try expectEqualStrings("b.zig", ed.path.?);
}

test "same file: a file read with the stamp of an open buffer switches to it" {
    var ed = try two();
    defer ed.deinit();
    // `link` names src/a.zig: the file read is the one open, unchanged.
    try typeKeys(&ed, ":e link\r");
    ed.finishLoad(ed.takeRequest().?.load, try gpa.dupe(u8, "a\n"), stamp(1, 2, 3));
    try expectEqual(2, ed.bufferCount());
    try expectEqual(0, ed.buffers.current);
    try expectEqualStrings("src/a.zig", ed.path.?);
    try expectEqualStrings("\"link\" is \"src/a.zig\", open already", ed.message.text());
    try expect(!ed.message.is_error);
}

test "same file: the open buffer found keeps its unsaved changes" {
    var ed = try two();
    defer ed.deinit();
    try typeKeys(&ed, ":b 1\rd:bn\r");
    try typeKeys(&ed, ":e ../x/a.zig\r");
    ed.finishLoad(ed.takeRequest().?.load, try gpa.dupe(u8, "a\n"), stamp(1, 2, 3));
    try expectEqual(0, ed.buffers.current);
    try expectEqualStrings("\n", ed.doc.text());
    try expect(ed.doc.isModified());
}

test "same file: a link to the current buffer's file leaves it current" {
    var ed = try two();
    defer ed.deinit();
    try typeKeys(&ed, ":e /abs/b.zig\r");
    ed.finishLoad(ed.takeRequest().?.load, try gpa.dupe(u8, "b\n"), stamp(7, 2, 3));
    try expectEqual(2, ed.bufferCount());
    try expectEqual(1, ed.buffers.current);
    try expectEqualStrings("b.zig", ed.path.?);
}

test "same file: another stamp is another file, or one changed since" {
    var ed = try two();
    defer ed.deinit();
    // Same inode, but written since: it may be another file now.
    try typeKeys(&ed, ":e link\r");
    ed.finishLoad(ed.takeRequest().?.load, try gpa.dupe(u8, "a2\n"), stamp(1, 3, 4));
    try expectEqual(3, ed.bufferCount());
    try expectEqual(2, ed.buffers.current);
    try expectEqualStrings("link", ed.path.?);
}

test "same file: a buffer whose file was never looked at or is missing matches nothing" {
    var ed: Editor = try .init(gpa, "a", "a\n");
    defer ed.deinit();
    try typeKeys(&ed, ":e new\r");
    ed.finishLoad(ed.takeRequest().?.load, null, .missing);
    try typeKeys(&ed, ":e other\r");
    ed.finishLoad(ed.takeRequest().?.load, null, .missing);
    try typeKeys(&ed, ":e c\r");
    ed.finishLoad(ed.takeRequest().?.load, try gpa.dupe(u8, "c\n"), .unknown);
    try expectEqual(4, ed.bufferCount());
    try expectEqualStrings("c", ed.path.?);
}

test "same file: out of memory switching to the open buffer leaves every buffer as it was" {
    try std.testing.checkAllAllocationFailures(gpa, struct {
        fn run(a: std.mem.Allocator) !void {
            var ed: Editor = try .init(a, "src/a.zig", "a\n");
            defer ed.deinit();
            ed.disk = stamp(1, 2, 3);
            try ed.loaded("link", try a.dupe(u8, "a\n"), stamp(1, 2, 3));
            try expectEqual(1, ed.bufferCount());
            try expectEqualStrings("src/a.zig", ed.path.?);
            try expectEqualStrings("a\n", ed.doc.text());
        }
    }.run, .{});
}
