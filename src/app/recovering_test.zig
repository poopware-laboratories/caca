//! Tests for `recovering.zig`: the journal an earlier session left, read
//! and replayed off the event loop onto a copy of the text.

const std = @import("std");
const Recovering = @import("recovering.zig").Recovering;
const worker = @import("worker.zig");
const fs = @import("../fs.zig");
const Change = @import("../buffer.zig").Change;

const io = std.testing.io;
const gpa = std.testing.allocator;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

const ins_x = [_]Change{.{ .start = 0, .end = 0, .text = "x" }};

fn leave(dir: std.Io.Dir, target: []const u8, base: []const u8) !void {
    var j = try fs.journal.Journal.create(io, dir, target, .of(base), fs.journal.max_journal);
    try j.append(io, &ins_x);
    j.close(io);
}

test "recovering: replays the journal onto a copy of the text taken at the start" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "sub");
    try leave(tmp.dir, "sub/f", "abc\n");
    var text = "abc\n".*;
    const job = try Recovering.start(gpa, io, tmp.dir, "sub/f", &text, null, worker.later);
    defer job.destroy();
    // The text may change once it has started: the copy is what replays.
    text[0] = 'z';
    try expect(!job.isFinished());
    job.wait();
    try expect(job.isFinished());
    const answer = job.take().?;
    const r = (try answer.replayed).replayed;
    defer gpa.free(r.text);
    try expectEqualStrings("xabc\n", r.text);
    try expectEqual(1, r.sets);
    // Taken once.
    try expectEqual(null, job.take());
}

test "recovering: an answer not taken is freed with it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try leave(tmp.dir, "f", "abc\n");
    const job = try Recovering.start(gpa, io, tmp.dir, "f", "abc\n", null, worker.onThread);
    job.wait();
    job.destroy();
}

test "recovering: a journal gone since is missing, one that cannot be read failed" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const gone = try Recovering.start(gpa, io, tmp.dir, "f", "abc\n", null, worker.later);
    defer gone.destroy();
    gone.wait();
    try expect(gone.take().? == .missing);
    try tmp.dir.createDirPath(io, ".g.journal");
    const dir = try Recovering.start(gpa, io, tmp.dir, "g", "abc\n", null, worker.later);
    defer dir.destroy();
    dir.wait();
    try expect(dir.take().? == .failed);
}

test "recovering: one against other contents is answered so, unreplayed" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try leave(tmp.dir, "f", "abc\n");
    const job = try Recovering.start(gpa, io, tmp.dir, "f", "abd\n", null, worker.later);
    defer job.destroy();
    job.wait();
    try expect((try job.take().?.replayed) == .other_text);
}

test "recovering: cancelled before its read, it stops there" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try leave(tmp.dir, "f", "abc\n");
    const job = try Recovering.start(gpa, io, tmp.dir, "f", "abc\n", null, worker.later);
    defer job.destroy();
    job.cancel();
    job.wait();
    try expectError(error.Stopped, @as(fs.journal.ReadError!void, job.take().?.failed));
}

test "recovering: runs once, whoever runs it first" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try leave(tmp.dir, "f", "abc\n");
    const job = try Recovering.start(gpa, io, tmp.dir, "f", "abc\n", null, worker.later);
    defer job.destroy();
    job.runNow();
    const first = job.take().?;
    gpa.free((try first.replayed).replayed.text);
    // Neither runs it again: the answer was taken, and stays so.
    job.runNow();
    job.wait();
    try expectEqual(null, job.take());
}

test "recovering: a finished one wakes the loop through the notify pipe" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try leave(tmp.dir, "f", "abc\n");
    var fds: [2]std.posix.fd_t = undefined;
    try expectEqual(0, std.c.pipe(&fds));
    defer for (fds) |fd| {
        _ = std.c.close(fd);
    };
    const job = try Recovering.start(gpa, io, tmp.dir, "f", "abc\n", fds[1], worker.onThread);
    defer job.destroy();
    job.wait();
    var poll = [_]std.posix.pollfd{.{ .fd = fds[0], .events = std.posix.POLL.IN, .revents = 0 }};
    try expectEqual(1, try std.posix.poll(&poll, 0));
    var buf: [4]u8 = undefined;
    try expectEqual(1, std.c.read(fds[0], &buf, buf.len));
    try expectEqual('r', buf[0]);
    try expectEqual(0, try std.posix.poll(&poll, 0));
}

test "recovering: out of memory to start, nothing is left behind" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try std.testing.checkAllAllocationFailures(gpa, struct {
        fn run(a: std.mem.Allocator, dir: std.Io.Dir) !void {
            const job = try Recovering.start(a, io, dir, "f", "abc\n", null, worker.later);
            job.destroy();
        }
    }.run, .{tmp.dir});
}

test "recovering: out of memory to read or replay is its answer" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try leave(tmp.dir, "f", "abc\n");
    var fail_index: usize = 0;
    while (true) : (fail_index += 1) {
        var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = fail_index });
        const job = Recovering.start(failing.allocator(), io, tmp.dir, "f", "abc\n", null, worker.later) catch continue;
        defer job.destroy();
        job.wait();
        const answer = job.take().?;
        if (!failing.has_induced_failure) {
            failing.allocator().free((try answer.replayed).replayed.text);
            break;
        }
        switch (answer) {
            .failed => |e| try expectEqual(error.OutOfMemory, e),
            .replayed => |r| try expectError(error.OutOfMemory, r),
            .missing => return error.TestUnexpectedResult,
        }
    }
    try expect(fail_index > 2);
}
