//! Tests for `memory`: reading a process's peak from its status, and the
//! peaks of a whole process tree summed, on scripted trees.

const std = @import("std");
const memory = @import("memory.zig");

const expectEqual = std.testing.expectEqual;

test "memory: the peak of a status, in bytes" {
    const status = "Name:\tnvim\nVmPeak:\t  90000 kB\nVmSize:\t  80000 kB\nVmHWM:\t    9632 kB\nVmRSS:\t    9000 kB\n";
    try expectEqual(9632 * 1024, memory.highWater(status));
}

test "memory: a status without a peak, or with a malformed one, has none" {
    try expectEqual(null, memory.highWater("Name:\tzombie\nState:\tZ (zombie)\n"));
    try expectEqual(null, memory.highWater(""));
    try expectEqual(null, memory.highWater("VmHWM:\t  12x kB\n"));
    try expectEqual(null, memory.highWater("VmHWM:\t  12 MB\n"));
    try expectEqual(null, memory.highWater("VmHWM:\t  99999999999999999999 kB\n"));
    try expectEqual(null, memory.highWater("XVmHWM:\t 12 kB\n"));
}

test "memory: the peak is read wherever its line is, last line included" {
    try expectEqual(1024, memory.highWater("VmHWM:\t1 kB"));
    try expectEqual(0, memory.highWater("Name:\tx\nVmHWM:\t0 kB\n"));
}

/// A process tree as `/proc` shows it: each pid's status and children.
const Tree = struct {
    procs: []const Proc,

    const Proc = struct { pid: i32, kb: ?u64, children: []const u8 };

    fn find(self: Tree, pid: i32) ?Proc {
        for (self.procs) |p| if (p.pid == pid) return p;
        return null;
    }

    pub fn status(self: Tree, pid: i32, buf: []u8) ?[]const u8 {
        const p = self.find(pid) orelse return null;
        const kb = p.kb orelse return "State:\tZ (zombie)\n";
        return std.fmt.bufPrint(buf, "Name:\tx\nVmHWM:\t{d} kB\n", .{kb}) catch unreachable;
    }

    pub fn children(self: Tree, pid: i32, buf: []u8) []const u8 {
        const p = self.find(pid) orelse return "";
        @memcpy(buf[0..p.children.len], p.children);
        return buf[0..p.children.len];
    }
};

test "memory: a tree's peaks are summed, every descendant counted once" {
    const tree: Tree = .{ .procs = &.{
        .{ .pid = 10, .kb = 3000, .children = "11 12 " },
        .{ .pid = 11, .kb = 100, .children = "" },
        .{ .pid = 12, .kb = 9000, .children = "13\n" },
        .{ .pid = 13, .kb = 7, .children = "" },
    } };
    var peaks: memory.Peaks = .{};
    peaks.sample(10, tree);
    try expectEqual((3000 + 100 + 9000 + 7) * 1024, peaks.total());
    peaks.sample(10, tree);
    try expectEqual((3000 + 100 + 9000 + 7) * 1024, peaks.total());
}

test "memory: each process keeps its highest peak, even once it is gone" {
    var peaks: memory.Peaks = .{};
    peaks.sample(1, Tree{ .procs = &.{
        .{ .pid = 1, .kb = 50, .children = "2" },
        .{ .pid = 2, .kb = 400, .children = "" },
    } });
    peaks.sample(1, Tree{ .procs = &.{
        .{ .pid = 1, .kb = 80, .children = "3" },
        .{ .pid = 3, .kb = 20, .children = "" },
    } });
    try expectEqual((80 + 400 + 20) * 1024, peaks.total());
    peaks.note(1, 60 * 1024);
    try expectEqual((80 + 400 + 20) * 1024, peaks.total());
}

test "memory: a process without a peak (a zombie) or missing adds nothing" {
    var peaks: memory.Peaks = .{};
    peaks.sample(1, Tree{ .procs = &.{
        .{ .pid = 1, .kb = 5, .children = "2 3 junk 4" },
        .{ .pid = 2, .kb = null, .children = "" },
    } });
    try expectEqual(5 * 1024, peaks.total());
}

test "memory: a loop in the children read is walked once" {
    var peaks: memory.Peaks = .{};
    peaks.sample(1, Tree{ .procs = &.{
        .{ .pid = 1, .kb = 1, .children = "2" },
        .{ .pid = 2, .kb = 2, .children = "1 2" },
    } });
    try expectEqual(3 * 1024, peaks.total());
}

test "memory: past max_processes, further processes are not counted" {
    var procs: [memory.max_processes + 1]Tree.Proc = undefined;
    var lists: [memory.max_processes + 1][8]u8 = undefined;
    for (&procs, &lists, 0..) |*p, *l, i| {
        const next = std.fmt.bufPrint(l, "{d}", .{i + 2}) catch unreachable;
        p.* = .{ .pid = @intCast(i + 1), .kb = 1, .children = if (i == memory.max_processes) "" else next };
    }
    var peaks: memory.Peaks = .{};
    peaks.sample(1, Tree{ .procs = &procs });
    try expectEqual(memory.max_processes * 1024, peaks.total());
}

test "memory: a status as Linux writes it, every Vm line aligned with tabs and spaces" {
    const status = "Name:\tnvim\n" ++
        "Umask:\t0022\n" ++
        "State:\tS (sleeping)\n" ++
        "Tgid:\t4242\n" ++
        "Ngid:\t0\n" ++
        "Pid:\t4242\n" ++
        "PPid:\t4241\n" ++
        "TracerPid:\t0\n" ++
        "Uid:\t1000\t1000\t1000\t1000\n" ++
        "Gid:\t1000\t1000\t1000\t1000\n" ++
        "FDSize:\t64\n" ++
        "Groups:\t1000\n" ++
        "VmPeak:\t 1290348 kB\n" ++
        "VmSize:\t 1290348 kB\n" ++
        "VmLck:\t       0 kB\n" ++
        "VmPin:\t       0 kB\n" ++
        "VmHWM:\t 1233228 kB\n" ++
        "VmRSS:\t 1233228 kB\n" ++
        "RssAnon:\t 1226600 kB\n" ++
        "RssFile:\t    6628 kB\n" ++
        "VmData:\t 1229112 kB\n" ++
        "VmStk:\t     132 kB\n" ++
        "VmSwap:\t       0 kB\n" ++
        "Threads:\t2\n" ++
        "voluntary_ctxt_switches:\t15\n" ++
        "nonvoluntary_ctxt_switches:\t3\n";
    try expectEqual(1233228 * 1024, memory.highWater(status));
}

test "memory: note keeps the higher of two peaks, in either order" {
    var peaks: memory.Peaks = .{};
    peaks.note(7, 300);
    peaks.note(7, 100);
    peaks.note(8, 100);
    peaks.note(8, 300);
    try expectEqual(600, peaks.total());
    try expectEqual(2, peaks.len);
}

test "memory: at max_processes a new process is dropped, a known one still rises" {
    var peaks: memory.Peaks = .{};
    for (0..memory.max_processes) |i| peaks.note(@intCast(i), 1);
    peaks.note(-1, 1000);
    try expectEqual(memory.max_processes, peaks.total());
    peaks.note(0, 1000);
    try expectEqual(memory.max_processes - 1 + 1000, peaks.total());
    try expectEqual(memory.max_processes, peaks.len);
}

test "memory: the sum saturates rather than overflow" {
    var peaks: memory.Peaks = .{};
    peaks.note(1, std.math.maxInt(u64) - 1);
    peaks.note(2, 5);
    try expectEqual(std.math.maxInt(u64), peaks.total());
}

test "memory: a root already gone counts nothing, its children unread" {
    var peaks: memory.Peaks = .{};
    peaks.sample(1, Tree{ .procs = &.{
        .{ .pid = 2, .kb = 50, .children = "" },
    } });
    try expectEqual(0, peaks.total());
}

test "memory: a wide tree past max_processes counts the first processes found" {
    var procs: [memory.max_processes + 9]Tree.Proc = undefined;
    var list: [(memory.max_processes + 9) * 4]u8 = undefined;
    var w: std.Io.Writer = .fixed(&list);
    for (&procs, 0..) |*p, i| {
        p.* = .{ .pid = @intCast(i + 1), .kb = i + 1, .children = "" };
        if (i > 0) try w.print("{d} ", .{i + 1});
    }
    procs[0].children = w.buffered();
    var peaks: memory.Peaks = .{};
    peaks.sample(1, Tree{ .procs = &procs });
    // Pids 1 to max_processes, peaks of 1 to max_processes kB.
    try expectEqual(memory.max_processes * (memory.max_processes + 1) / 2 * 1024, peaks.total());
}

test "memory: the children of several threads, joined, with a pid repeated" {
    var peaks: memory.Peaks = .{};
    peaks.sample(1, Tree{ .procs = &.{
        .{ .pid = 1, .kb = 1, .children = "2 3 \n2 4 \t" },
        .{ .pid = 2, .kb = 10, .children = "" },
        .{ .pid = 3, .kb = 100, .children = "" },
        .{ .pid = 4, .kb = 1000, .children = "" },
    } });
    try expectEqual(1111 * 1024, peaks.total());
    try expectEqual(4, peaks.len);
}

test "memory: a pid listed many times takes one place, leaving room for the rest" {
    var list: [memory.max_processes * 2 + 2]u8 = undefined;
    for (0..memory.max_processes) |i| list[i * 2 ..][0..2].* = "2 ".*;
    list[memory.max_processes * 2 ..][0..2].* = "3 ".*;
    var peaks: memory.Peaks = .{};
    peaks.sample(1, Tree{ .procs = &.{
        .{ .pid = 1, .kb = 1, .children = &list },
        .{ .pid = 2, .kb = 10, .children = "" },
        .{ .pid = 3, .kb = 100, .children = "" },
    } });
    try expectEqual(111 * 1024, peaks.total());
}
