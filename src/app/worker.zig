//! How a save, a load or a `:recover` is started (see AGENTS.md, "Concurrency"): on a
//! thread of its own, or, in tests, not at all until the test runs it, so
//! the order of keys and answers is the test's to choose.

const std = @import("std");

/// One piece of work: `run(ctx)`, once.
pub const Job = struct {
    ctx: *anyopaque,
    run: *const fn (ctx: *anyopaque) void,
};

/// Starts `job`, returning its thread to join, or null when it has run
/// already or is left for its owner to run.
pub const Start = *const fn (job: Job) ?std.Thread;

/// Runs `job` on a thread of its own; on the caller's, before returning,
/// when no thread can be started.
pub fn onThread(job: Job) ?std.Thread {
    return std.Thread.spawn(.{}, runJob, .{job}) catch {
        job.run(job.ctx);
        return null;
    };
}

/// Starts nothing: the job's owner runs it when a test says, or when it
/// is waited for.
pub fn later(job: Job) ?std.Thread {
    _ = job;
    return null;
}

fn runJob(job: Job) void {
    job.run(job.ctx);
}
