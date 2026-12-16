//! Tests for `version.zig`: the line `--version` prints.

const std = @import("std");
const builtin = @import("builtin");
const build_options = @import("build_options");
const version = @import("version.zig");

const expect = std.testing.expect;
const expectEqualStrings = std.testing.expectEqualStrings;

fn line(buf: []u8, info: version.Info) ![]const u8 {
    var w: std.Io.Writer = .fixed(buf);
    try version.write(&w, info);
    return w.buffered();
}

test "version: the line names the version and how the build was made" {
    var buf: [256]u8 = undefined;
    try expectEqualStrings(
        "caca 0.1.121 (commit 3f2a1b9, zig 0.17.1, optimize=safe, lto=full, mimalloc-secure=on, target=x86_64-linux)\n",
        try line(&buf, .{
            .version = "0.1.121",
            .commit = "3f2a1b9",
            .zig = "0.17.1",
            .optimize = "safe",
            .lto = "full",
            .mimalloc_secure = "on",
            .target = "x86_64-linux",
        }),
    );
}

test "version: a build with no commit to name leaves it out" {
    var buf: [256]u8 = undefined;
    try expectEqualStrings(
        "caca 0.1.121 (zig 0.17.1, optimize=debug, lto=none, mimalloc-secure=off, target=aarch64-macos)\n",
        try line(&buf, .{
            .version = "0.1.121",
            .commit = "",
            .zig = "0.17.1",
            .optimize = "debug",
            .lto = "none",
            .mimalloc_secure = "off",
            .target = "aarch64-macos",
        }),
    );
}

test "version: every option value is printed under the name it was given" {
    const cases = .{
        .{ "debug", "none", "off" },
        .{ "safe", "full", "on" },
        .{ "fast", "thin", "full" },
        .{ "small", "none", "on" },
    };
    inline for (cases) |c| {
        var buf: [256]u8 = undefined;
        try expectEqualStrings(
            "caca 1 (zig z, optimize=" ++ c[0] ++ ", lto=" ++ c[1] ++ ", mimalloc-secure=" ++ c[2] ++ ", target=t)\n",
            try line(&buf, .{
                .version = "1",
                .commit = "",
                .zig = "z",
                .optimize = c[0],
                .lto = c[1],
                .mimalloc_secure = c[2],
                .target = "t",
            }),
        );
    }
}

test "version: the build says what it was built with" {
    const info = version.built();
    try expectEqualStrings(build_options.version, info.version);
    try expectEqualStrings(build_options.commit, info.commit);
    try expectEqualStrings(builtin.zig_version_string, info.zig);
    try expectEqualStrings(@tagName(builtin.mode), info.optimize);
    try expectEqualStrings(build_options.lto, info.lto);
    try expectEqualStrings(build_options.mimalloc_secure, info.mimalloc_secure);
    // The target as `-Dtarget` takes it: the architecture, a dash, the OS.
    const arch = @tagName(builtin.target.cpu.arch);
    const os = @tagName(builtin.target.os.tag);
    try expectEqualStrings(arch, info.target[0..arch.len]);
    try expectEqualStrings(os, info.target[arch.len + 1 ..]);
}

test "version: the line the build prints carries its own version and target" {
    const info = version.built();
    var buf: [256]u8 = undefined;
    const text = try line(&buf, info);
    try expect(std.mem.startsWith(u8, text, "caca " ++ build_options.version ++ " ("));
    var tail_buf: [128]u8 = undefined;
    const tail = try std.fmt.bufPrint(&tail_buf, "target={s})\n", .{info.target});
    try expect(std.mem.endsWith(u8, text, tail));
    // One line: nothing to break a prompt or a status line.
    try std.testing.expectEqual(1, std.mem.count(u8, text, "\n"));
}

test "version: the dirty mark Nix adds to a revision is printed as it is" {
    var buf: [256]u8 = undefined;
    try expectEqualStrings(
        "caca 0.1.121 (commit 3634251-dirty, zig 0.17.1, optimize=safe, lto=full, mimalloc-secure=on, target=x86_64-linux)\n",
        try line(&buf, .{
            .version = "0.1.121",
            .commit = "3634251-dirty",
            .zig = "0.17.1",
            .optimize = "safe",
            .lto = "full",
            .mimalloc_secure = "on",
            .target = "x86_64-linux",
        }),
    );
}

test "version: a writer with no room fails, as every writer does" {
    var buf: [8]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try std.testing.expectError(error.WriteFailed, version.write(&w, .{
        .version = "0.1.121",
        .commit = "",
        .zig = "0.17.1",
        .optimize = "safe",
        .lto = "full",
        .mimalloc_secure = "on",
        .target = "x86_64-linux",
    }));
}
