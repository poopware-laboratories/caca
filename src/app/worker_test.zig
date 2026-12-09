//! Tests for `worker.zig`: how a save or a load is started, on a thread
//! of its own or when a test chooses.

const std = @import("std");
const worker = @import("worker.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

const Counter = struct {
    runs: std.atomic.Value(u32) = .init(0),
    thread: ?std.Thread.Id = null,

    fn run(ctx: *anyopaque) void {
        const self: *Counter = @ptrCast(@alignCast(ctx));
        self.thread = std.Thread.getCurrentId();
        _ = self.runs.fetchAdd(1, .release);
    }

    fn job(self: *Counter) worker.Job {
        return .{ .ctx = self, .run = run };
    }
};

test "worker: on a thread, the job runs once, away from the caller" {
    var c: Counter = .{};
    const thread = worker.onThread(c.job());
    if (thread) |t| {
        t.join();
        try expect(c.thread.? != std.Thread.getCurrentId());
    }
    try expectEqual(1, c.runs.load(.acquire));
}

test "worker: later starts nothing; the job waits for whoever runs it" {
    var c: Counter = .{};
    try expectEqual(null, worker.later(c.job()));
    try expectEqual(0, c.runs.load(.acquire));
    c.job().run(c.job().ctx);
    try expectEqual(1, c.runs.load(.acquire));
    try expectEqual(std.Thread.getCurrentId(), c.thread.?);
}
