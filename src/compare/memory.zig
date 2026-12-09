//! The peak memory of an editor and every process it starts, for
//! `zig build compare`: Neovim's terminal interface, for one, keeps its
//! text in a child process. Each process's own peak is its `VmHWM`, the
//! "peak resident set size" of `/proc/<pid>/status` (proc(5)), kept at its
//! highest while the tree is sampled, then summed. Pure: the caller reads
//! `/proc` (`src/bench/pty.zig`).

const std = @import("std");

/// The most processes counted in one tree; any past it are not.
pub const max_processes = 64;

/// The `VmHWM` line of a `/proc/<pid>/status`, in bytes; null when there
/// is none (a zombie has none) or it is malformed.
pub fn highWater(status: []const u8) ?u64 {
    var lines = std.mem.splitScalar(u8, status, '\n');
    while (lines.next()) |line| {
        const rest = std.mem.cutPrefix(u8, line, "VmHWM:") orelse continue;
        const value = std.mem.trim(u8, rest, " \t");
        const kb = std.mem.cutSuffix(u8, value, " kB") orelse return null;
        const n = std.fmt.parseInt(u64, std.mem.trim(u8, kb, " \t"), 10) catch return null;
        return std.math.mul(u64, n, 1024) catch null;
    }
    return null;
}

/// The highest peak seen of each process in a tree.
pub const Peaks = struct {
    seen: [max_processes]struct { pid: i32, bytes: u64 } = undefined,
    len: usize = 0,

    /// Records `peak` bytes for `pid`, keeping the higher of it and what
    /// was seen before. A new process past `max_processes` is dropped.
    pub fn note(self: *Peaks, pid: i32, peak: u64) void {
        for (self.seen[0..self.len]) |*p| {
            if (p.pid != pid) continue;
            p.bytes = @max(p.bytes, peak);
            return;
        }
        if (self.len == max_processes) return;
        self.seen[self.len] = .{ .pid = pid, .bytes = peak };
        self.len += 1;
    }

    /// The sum of every process's peak.
    pub fn total(self: *const Peaks) u64 {
        var sum: u64 = 0;
        for (self.seen[0..self.len]) |p| sum +|= p.bytes;
        return sum;
    }

    /// Notes the peak of `root` and of every process under it, each once,
    /// at most `max_processes`. `source` reads `/proc`: `status(pid, buf)`
    /// is the status text, null once the process is gone, and
    /// `children(pid, buf)` the pids of its children, separated by white
    /// space.
    pub fn sample(self: *Peaks, root: i32, source: anytype) void {
        var tree: [max_processes]i32 = undefined;
        tree[0] = root;
        var count: usize = 1;
        var buf: [4096]u8 = undefined;
        for (0..max_processes) |next| {
            if (next == count) break;
            const pid = tree[next];
            if (source.status(pid, &buf)) |status| self.note(pid, highWater(status) orelse 0);
            var words = std.mem.tokenizeAny(u8, source.children(pid, &buf), " \t\n");
            while (words.next()) |word| {
                const child = std.fmt.parseInt(i32, word, 10) catch continue;
                if (count == max_processes or std.mem.indexOfScalar(i32, tree[0..count], child) != null) continue;
                tree[count] = child;
                count += 1;
            }
        }
    }
};
