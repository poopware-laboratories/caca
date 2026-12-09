//! `Recovering`: one `:recover` on its own thread. It reads the journal
//! an earlier session left beside a file and replays it onto a copy of
//! the buffer's text taken when it started, so a journal near
//! `max_journal` does not freeze typing. It says it has finished as
//! `loading.zig` does: an atomic flag, then a byte on the wake pipe.

const std = @import("std");
const fs = @import("../fs.zig");
const replay = @import("../journal.zig").replay;
const worker = @import("worker.zig");

/// What a recovery found.
pub const Answer = union(enum) {
    /// The journal could not be read, or the read was stopped.
    failed: fs.journal.ReadError,
    /// No journal is there any more.
    missing,
    /// It was read and replayed; a replayed text is owned by whoever
    /// takes the answer.
    replayed: error{OutOfMemory}!replay.Outcome,
};

pub const Recovering = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    dir: std.Io.Dir,
    /// The document's path, whose journal is read; owned.
    path: []u8,
    /// The text the journal replays onto; an owned copy.
    text: []u8,
    /// Written a byte once it has finished; borrowed.
    notify: ?std.posix.fd_t,
    /// Set by the thread before `finished`.
    answer: ?Answer = null,
    finished: std.atomic.Value(bool) = .init(false),
    /// Set by `cancel`: the read stops at its next step.
    cancelled: std.atomic.Value(bool) = .init(false),
    /// Set by whoever runs the work, before running it, so it runs once.
    started: std.atomic.Value(bool) = .init(false),
    thread: ?std.Thread = null,

    /// Starts reading the journal beside `path` in `dir` and replaying
    /// it onto a copy of `text`, as `begin` runs it; `gpa` must be safe
    /// to use from another thread. Caller owns the result: `wait` for
    /// it, then `destroy` it.
    pub fn start(
        gpa: std.mem.Allocator,
        io: std.Io,
        dir: std.Io.Dir,
        path: []const u8,
        text: []const u8,
        notify: ?std.posix.fd_t,
        begin: worker.Start,
    ) error{OutOfMemory}!*Recovering {
        const self = try gpa.create(Recovering);
        errdefer gpa.destroy(self);
        const own_path = try gpa.dupe(u8, path);
        errdefer gpa.free(own_path);
        const own_text = try gpa.dupe(u8, text);
        self.* = .{ .gpa = gpa, .io = io, .dir = dir, .path = own_path, .text = own_text, .notify = notify };
        self.thread = begin(.{ .ctx = self, .run = runJob });
        return self;
    }

    fn runJob(ctx: *anyopaque) void {
        const self: *Recovering = @ptrCast(@alignCast(ctx));
        self.runNow();
    }

    /// Does the work here and now, unless it has begun already: for
    /// tests that started it `worker.later`.
    pub fn runNow(self: *Recovering) void {
        if (self.started.swap(true, .acq_rel)) return;
        self.answer = self.run();
        self.finished.store(true, .release);
        // A full pipe already holds a wakeup.
        if (self.notify) |fd| _ = std.c.write(fd, "r", 1);
    }

    fn run(self: *Recovering) Answer {
        const read = fs.journal.readUntil(self.io, self.gpa, self.dir, self.path, fs.journal.max_journal, &self.cancelled);
        const bytes = (read catch |e| return .{ .failed = e }) orelse return .missing;
        defer self.gpa.free(bytes);
        return .{ .replayed = replay.replay(self.gpa, bytes, self.text, fs.max_file) };
    }

    /// Asks the read to stop, from any thread: nobody wants it any more.
    /// A replay under way is not stopped. `wait` for it all the same.
    pub fn cancel(self: *Recovering) void {
        self.cancelled.store(true, .release);
    }

    /// Whether it is over, so `wait` returns at once.
    pub fn isFinished(self: *const Recovering) bool {
        return self.finished.load(.acquire);
    }

    /// Waits until it is over, running it here if nothing has.
    pub fn wait(self: *Recovering) void {
        if (self.thread) |t| t.join() else self.runNow();
        self.thread = null;
    }

    /// The answer of one that is over, which the caller owns from here;
    /// later calls return null.
    pub fn take(self: *Recovering) ?Answer {
        std.debug.assert(self.thread == null);
        defer self.answer = null;
        return self.answer;
    }

    /// Frees one that is over (see `wait`), with an answer not taken.
    pub fn destroy(self: *Recovering) void {
        std.debug.assert(self.thread == null);
        if (self.answer) |a| switch (a) {
            .replayed => |r| if (r) |outcome| switch (outcome) {
                .replayed => |done| self.gpa.free(done.text),
                else => {},
            } else |_| {},
            else => {},
        };
        self.gpa.free(self.text);
        self.gpa.free(self.path);
        self.gpa.destroy(self);
    }
};
