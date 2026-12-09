//! Tests that a file's bytes, once read, become its buffer's text where
//! they are: a large file is never held twice while it loads.

const std = @import("std");
const Editor = @import("editor.zig").Editor;

const gpa = std.testing.allocator;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

test "load copy: a file loaded in place keeps the bytes read" {
    var ed: Editor = try .init(gpa, "a.txt", "");
    defer ed.deinit();
    const bytes = try gpa.dupe(u8, "one\ntwo\n");
    try ed.loaded("a.txt", bytes, .unknown);
    try expectEqual(bytes.ptr, ed.doc.text().ptr);
    try expectEqualStrings("one\ntwo\n", ed.doc.text());
    try expect(!ed.doc.isModified());
}

test "load copy: a file opened beside the current one keeps the bytes read" {
    var ed: Editor = try .init(gpa, "a.txt", "alpha\n");
    defer ed.deinit();
    const bytes = try gpa.dupe(u8, "beta\n");
    ed.finishLoad("b.txt", bytes, .unknown);
    try expectEqual(1, ed.buffers.current);
    try expectEqualStrings("b.txt", ed.path.?);
    try expectEqual(bytes.ptr, ed.doc.text().ptr);
    try expectEqualStrings("beta\n", ed.doc.text());
}

test "load copy: a byte order mark and CRLF endings come off in the bytes read" {
    var ed: Editor = try .init(gpa, "a.txt", "");
    defer ed.deinit();
    try ed.loaded("a.txt", try gpa.dupe(u8, "\xef\xbb\xbfone\r\ntwo\r\n"), .unknown);
    try expectEqualStrings("one\ntwo\n", ed.doc.text());
    try expect(ed.form.bom);
    try expectEqual(.crlf, ed.form.ending);
    try expect(!ed.doc.isModified());
}

test "load copy: a file without a final newline gets one, and remembers it had none" {
    var ed: Editor = try .init(gpa, "a.txt", "");
    defer ed.deinit();
    try ed.loaded("a.txt", try gpa.dupe(u8, "one\ntwo"), .unknown);
    try expectEqualStrings("one\ntwo\n", ed.doc.text());
    try expect(!ed.form.final_newline);
    try expectEqual(2, ed.doc.buffer.lineCount());
}

test "load copy: a load that runs out of memory frees the bytes and leaves the editor as it was" {
    try std.testing.checkAllAllocationFailures(gpa, struct {
        fn run(a: std.mem.Allocator, in_place: bool) !void {
            var ed: Editor = try .init(a, "a.txt", "alpha\n");
            defer ed.deinit();
            const bytes = try a.dupe(u8, "\xef\xbb\xbfone\r\ntwo");
            ed.loaded(if (in_place) "a.txt" else "b.txt", bytes, .unknown) catch |err| {
                try expectEqualStrings("alpha\n", ed.doc.text());
                try expectEqualStrings("a.txt", ed.path.?);
                try expectEqual(0, ed.buffers.current);
                return err;
            };
            try expectEqualStrings("one\ntwo\n", ed.doc.text());
        }
    }.run, .{true});
    try std.testing.checkAllAllocationFailures(gpa, struct {
        fn run(a: std.mem.Allocator) !void {
            var ed: Editor = try .init(a, "a.txt", "alpha\n");
            defer ed.deinit();
            const bytes = try a.dupe(u8, "beta");
            ed.loaded("b.txt", bytes, .unknown) catch |err| {
                try expectEqualStrings("alpha\n", ed.doc.text());
                try expectEqual(0, ed.buffers.current);
                try expectEqual(1, ed.bufferCount());
                return err;
            };
            try expectEqualStrings("beta\n", ed.doc.text());
            try expectEqual(2, ed.bufferCount());
        }
    }.run, .{});
}
