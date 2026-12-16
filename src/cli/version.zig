//! The `--version` line: the version, and how this build was made (the
//! options `zig build` took, the compiler, and the commit), so a bug
//! report says which build it is and how to make another like it.

const std = @import("std");
const builtin = @import("builtin");
const build_options = @import("build_options");

/// What a build says of itself. Each name but the commit and the
/// compiler is the one `zig build` takes, so the same build can be made
/// with the options the line prints.
pub const Info = struct {
    version: []const u8,
    /// The commit the build is from, empty where it could not say.
    commit: []const u8,
    /// The compiler's version, `0.17.1` and the like.
    zig: []const u8,
    /// `-Doptimize=`: `debug`, `safe`, `fast` or `small`.
    optimize: []const u8,
    /// `-Dlto=`: `none`, `full` or `thin`.
    lto: []const u8,
    /// `-Dmimalloc-secure=`: `off`, `on` or `full`.
    mimalloc_secure: []const u8,
    /// `-Dtarget=`, as a triple: `x86_64-linux` and the like.
    target: []const u8,
};

/// This build's own `Info`, from its options and the compiler that made it.
pub fn built() Info {
    return .{
        .version = build_options.version,
        .commit = build_options.commit,
        .zig = builtin.zig_version_string,
        .optimize = @tagName(builtin.mode),
        .lto = build_options.lto,
        .mimalloc_secure = build_options.mimalloc_secure,
        .target = std.fmt.comptimePrint("{s}-{s}", .{
            @tagName(builtin.target.cpu.arch),
            @tagName(builtin.target.os.tag),
        }),
    };
}

/// Writes the line `--version` prints: the version, then how it was built,
/// on one line, without the commit where there is none to name.
pub fn write(w: *std.Io.Writer, info: Info) std.Io.Writer.Error!void {
    try w.print("caca {s} (", .{info.version});
    if (info.commit.len != 0) try w.print("commit {s}, ", .{info.commit});
    try w.print("zig {s}, optimize={s}, lto={s}, mimalloc-secure={s}, target={s})\n", .{
        info.zig, info.optimize, info.lto, info.mimalloc_secure, info.target,
    });
}

test {
    _ = @import("version_test.zig");
}
