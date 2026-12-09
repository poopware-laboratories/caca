//! The crash journal's file: beside its document, hidden and named after
//! it (`.notes.txt.journal`), so a later start finds the one a crash
//! left. It starts with the header of the text the changes apply to, then
//! takes each change set as it is made, synced, up to a limit; `read`
//! gives it back to a later start (`journal/` has the format).

const std = @import("std");
const files = @import("file.zig");
const format = @import("../journal.zig");
const Change = @import("../buffer.zig").change.Change;

const Io = std.Io;
const Dir = Io.Dir;
const File = Io.File;

pub const max_name = files.max_name;

/// The largest journal written by default, in bytes: past it, changes
/// are no longer journaled.
pub const max_journal = 1 << 30;

const suffix = ".journal";

/// The journal's name for a document named `base`: a dot in front unless
/// `base` has one, and `base` cut between characters when the whole
/// would pass `max_name`. Returns a slice of `buf`.
pub fn name(buf: *[max_name]u8, base: []const u8) []const u8 {
    const dot: []const u8 = if (std.mem.startsWith(u8, base, ".")) "" else ".";
    const kept = files.fitName(base, max_name - dot.len - suffix.len);
    // `kept` leaves room for the rest, so it always fits.
    return std.fmt.bufPrint(buf, "{s}{s}" ++ suffix, .{ dot, kept }) catch unreachable;
}

/// The path of the journal of the document at `target`: beside it, in
/// the same directory. Returns a slice of `buf`.
pub fn pathOf(buf: *[Dir.max_path_bytes]u8, target: []const u8) error{NameTooLong}![]const u8 {
    const doc = std.fs.path.basename(target);
    var name_buf: [max_name]u8 = undefined;
    const n = name(&name_buf, doc);
    return std.fmt.bufPrint(buf, "{s}{s}", .{ target[0 .. target.len - doc.len], n }) catch error.NameTooLong;
}

pub const ReadError = files.LoadError;

/// The journal an earlier session left beside the document at `target`,
/// at most `limit` bytes; null when there is none. Caller owns the bytes.
pub fn read(io: Io, gpa: std.mem.Allocator, dir: Dir, target: []const u8, limit: usize) ReadError!?[]u8 {
    return readUntil(io, gpa, dir, target, limit, &.init(false));
}

/// As `read`, failing with `error.Stopped` once `stop` is set (see
/// `files.loadUntil`): nobody wants it any more.
pub fn readUntil(io: Io, gpa: std.mem.Allocator, dir: Dir, target: []const u8, limit: usize, stop: *const std.atomic.Value(bool)) ReadError!?[]u8 {
    var buf: [Dir.max_path_bytes]u8 = undefined;
    const p = try pathOf(&buf, target);
    return files.loadUntil(io, gpa, dir, p, limit, stop) catch |e| switch (e) {
        error.NoDirectory => null,
        else => |other| other,
    };
}

pub const CreateError = File.OpenError || File.SetPermissionsError || File.WritePositionalError ||
    File.SyncError || error{ NameTooLong, Full };

pub const AppendError = File.WritePositionalError || File.SyncError || format.record.EncodeError || error{ Full, Broken };

pub const Journal = struct {
    file: File,
    path_buf: [Dir.max_path_bytes]u8,
    path_len: usize,
    /// The bytes written so far; the next record starts here.
    written: u64,
    limit: u64,
    /// A write failed part way, or a change set was refused: what comes
    /// after would not replay, so nothing more is written.
    stopped: ?error{ Full, Broken } = null,

    /// Starts the journal of the document at `target` in `dir`, whose
    /// text is `base` (`journal.header.Base.of`), with at most `limit`
    /// bytes. A journal already
    /// there, a crash's, is left as it is: `error.PathAlreadyExists`.
    /// Caller closes or removes it.
    pub fn create(io: Io, dir: Dir, target: []const u8, base: format.header.Base, limit: u64) CreateError!Journal {
        if (limit < format.header.len) return error.Full;
        var self: Journal = .{ .file = undefined, .path_buf = undefined, .path_len = 0, .written = 0, .limit = limit };
        const p = try pathOf(&self.path_buf, target);
        self.path_len = p.len;
        self.file = try dir.createFile(io, p, .{ .exclusive = true });
        errdefer {
            self.file.close(io);
            // One that cannot be deleted is left, empty or with a header
            // alone: a replay finds nothing in it.
            dir.deleteFile(io, p) catch {};
        }
        if (File.Permissions.has_executable_bit) try self.file.setPermissions(io, .fromMode(0o600));
        const head = format.header.encode(base);
        try self.file.writePositionalAll(io, &head, 0);
        try self.file.sync(io);
        self.written = head.len;
        return self;
    }

    /// Its path, relative to the directory it was created in.
    pub fn path(self: *const Journal) []const u8 {
        return self.path_buf[0..self.path_len];
    }

    /// Writes `changes` at the journal's end and syncs it. A change set
    /// that would pass the limit is refused whole with `error.Full`; after
    /// that, or a write that failed, every append fails the same way.
    pub fn append(self: *Journal, io: Io, changes: []const Change) AppendError!void {
        if (self.stopped) |e| return e;
        if (self.written + format.record.size(changes) > self.limit) {
            self.stopped = error.Full;
            return error.Full;
        }
        errdefer self.stopped = error.Broken;
        var buf: [4096]u8 = undefined;
        var w = self.file.writer(io, &buf);
        w.pos = self.written;
        format.record.encode(&w.interface, changes) catch |e| return w.err orelse e;
        w.interface.flush() catch return w.err.?;
        try self.file.sync(io);
        self.written += format.record.size(changes);
    }

    /// Closes the journal and leaves it on disk.
    pub fn close(self: *Journal, io: Io) void {
        self.file.close(io);
        self.* = undefined;
    }

    /// Closes the journal and deletes it: its changes are saved, or
    /// nobody wants them.
    pub fn remove(self: *Journal, io: Io, dir: Dir) Dir.DeleteFileError!void {
        self.file.close(io);
        defer self.* = undefined;
        try dir.deleteFile(io, self.path());
    }
};
