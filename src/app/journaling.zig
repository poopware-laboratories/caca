//! The crash journal of every buffer with a file (`fs/journal.zig`):
//! created on its first change, from the text before it; appended to
//! with each change set its document applied (undo and redo included);
//! started again from the saved text once a save is in; removed when
//! the buffer is closed or the editor quits; kept, closed, when the
//! session ends any other way, for a later start to find. A journal
//! that cannot be written is said once and editing goes on, unjournaled
//! until the next save. A journal an earlier session left is said when
//! its file is opened and never touched unasked: `:recover` replays it
//! into the buffer, read and replayed off the loop (`recover`, then
//! `replayed`), `:recover!` deletes it; until then the buffer has none
//! of its own. Shell code: it writes files.

const std = @import("std");
const fs = @import("../fs.zig");
const header = @import("../journal.zig").header;
const Answer = @import("recovering.zig").Answer;
const Document = @import("../edit.zig").Document;
const Editor = @import("editor.zig").Editor;
const Message = @import("editor.zig").Message;
const buffers = @import("buffers.zig");

const Io = std.Io;
const Dir = Io.Dir;

/// One buffer's journal, found by its file's path.
const Entry = struct {
    /// Owned.
    path: []u8,
    /// The text the journal starts from, taken before the first change.
    base: header.Base,
    /// Created on the first change set.
    file: ?fs.journal.Journal = null,
    /// The document's kept sets already in `file`: during a save they
    /// stay kept, for the journal that starts once it is in.
    appended: usize = 0,
    /// The text a save in flight writes.
    saving: ?header.Base = null,
    /// Journaling failed, and was said: nothing is written until a save.
    stopped: bool = false,
    /// A journal an earlier session left is beside the file: this one
    /// keeps none until it is replayed or deleted.
    left: bool = false,
    seen: bool = false,

    fn removeFile(self: *Entry, io: Io, dir: Dir) void {
        var j = self.file orelse return;
        self.file = null;
        // One that cannot be deleted is left: a replay checks its base
        // against the file and refuses it once the file was saved.
        j.remove(io, dir) catch {};
    }
};

pub const Journals = struct {
    entries: std.ArrayList(Entry) = .empty,
    /// The most bytes a journal takes.
    limit: u64 = fs.journal.max_journal,

    /// Closes every journal: removes them after a quit (`remove`), when
    /// every change was saved or discarded, and keeps them otherwise.
    pub fn deinit(self: *Journals, gpa: std.mem.Allocator, io: Io, dir: Dir, remove: bool) void {
        for (self.entries.items) |*e| {
            if (remove) e.removeFile(io, dir) else if (e.file) |*j| j.close(io);
            gpa.free(e.path);
        }
        self.entries.deinit(gpa);
        self.* = undefined;
    }

    /// Starts following the buffers open now, before any change.
    pub fn track(self: *Journals, gpa: std.mem.Allocator, io: Io, dir: Dir, ed: *Editor) error{OutOfMemory}!void {
        for (0..buffers.bufferCount(ed)) |i| try self.visit(gpa, io, dir, ed, i);
    }

    /// Writes the change sets every buffer applied since the last call,
    /// starts the journals of buffers new to it, and removes those of
    /// buffers closed since. Out of memory, a buffer new to it is tried
    /// again next time.
    pub fn sync(self: *Journals, gpa: std.mem.Allocator, io: Io, dir: Dir, ed: *Editor) void {
        for (self.entries.items) |*e| e.seen = false;
        for (0..buffers.bufferCount(ed)) |i| self.visit(gpa, io, dir, ed, i) catch ed.outOfMemory();
        var i: usize = 0;
        while (i < self.entries.items.len) {
            const e = &self.entries.items[i];
            if (e.seen) {
                i += 1;
                continue;
            }
            e.removeFile(io, dir);
            gpa.free(e.path);
            _ = self.entries.swapRemove(i);
        }
    }

    fn visit(self: *Journals, gpa: std.mem.Allocator, io: Io, dir: Dir, ed: *Editor, i: usize) error{OutOfMemory}!void {
        const path = buffers.buffer(ed, i).path orelse return;
        const doc = buffers.document(ed, i);
        const found = self.find(path);
        const e = found orelse try self.add(gpa, path);
        e.seen = true;
        if (found == null or doc.applied == null) {
            // A document just read, or new to its path: what it applies
            // from now on starts from its text.
            e.removeFile(io, dir);
            e.* = .{ .path = e.path, .base = .of(doc.text()), .seen = true };
            if (leftBeside(io, dir, path)) {
                e.left = true;
                e.stopped = true;
                var buf: [Dir.max_path_bytes]u8 = undefined;
                ed.message.set(true, "\"{f}\" is left from an earlier session: :recover replays it, :recover! deletes it", .{Message.path(journalPath(&buf, path))});
            }
            doc.keepApplied();
            doc.applied.?.clear(doc.gpa);
            doc.applied.?.lost = false;
            return;
        }
        self.write(io, dir, e, doc, ed);
    }

    fn find(self: *Journals, path: []const u8) ?*Entry {
        for (self.entries.items) |*e| {
            if (std.mem.eql(u8, e.path, path)) return e;
        }
        return null;
    }

    /// An entry for `path`, with a base `sync` sets before using it.
    fn add(self: *Journals, gpa: std.mem.Allocator, path: []const u8) error{OutOfMemory}!*Entry {
        try self.entries.ensureUnusedCapacity(gpa, 1);
        const owned = try gpa.dupe(u8, path);
        self.entries.appendAssumeCapacity(.{ .path = owned, .base = undefined });
        return &self.entries.items[self.entries.items.len - 1];
    }

    fn write(self: *Journals, io: Io, dir: Dir, e: *Entry, doc: *Document, ed: *Editor) void {
        const a = &doc.applied.?;
        if (a.lost) stop(e, ed, error.OutOfMemory);
        if (!e.stopped) for (a.sets.items[e.appended..]) |set| {
            if (e.file == null) e.file = fs.journal.Journal.create(io, dir, e.path, e.base, self.limit) catch |err| return stop(e, ed, err);
            e.file.?.append(io, set.changes) catch |err| return stop(e, ed, err);
            e.appended += 1;
        };
        if (e.saving != null) return;
        a.clear(doc.gpa);
        e.appended = 0;
    }

    fn stop(e: *Entry, ed: *Editor, err: anyerror) void {
        if (e.stopped) return;
        e.stopped = true;
        ed.message.set(true, "cannot journal \"{f}\": {s}; editing goes on", .{ Message.path(e.path), fs.describe(err) });
    }

    /// The current buffer's text is being saved to `path`. The sets it
    /// applies meanwhile are kept, for the journal after the save.
    pub fn beginSave(self: *Journals, ed: *Editor, path: []const u8) void {
        const open = ed.path orelse return;
        if (!std.mem.eql(u8, open, path)) return;
        const e = self.find(path) orelse return;
        const a = if (ed.doc.applied) |*a| a else return;
        e.saving = .of(ed.doc.text());
        // A journal stopped before is started again from the saved
        // text, with the sets from now on.
        a.clear(ed.gpa);
        a.lost = false;
        e.appended = 0;
    }

    /// The save `beginSave` saw is over. Once in (`ok`), the journal
    /// starts again from the saved text, holding the sets applied
    /// since; otherwise it goes on as it was.
    pub fn endSave(self: *Journals, io: Io, dir: Dir, ed: *Editor, ok: bool) void {
        const path = ed.path orelse return;
        const e = self.find(path) orelse return;
        const saved = e.saving orelse return;
        e.saving = null;
        const doc = &ed.doc;
        if (ok) {
            e.removeFile(io, dir);
            e.base = saved;
            e.stopped = e.left;
            e.appended = 0;
        } else if (doc.applied) |*a| {
            // Already in the journal, unless it stopped.
            a.clear(ed.gpa);
            e.appended = 0;
        }
        self.write(io, dir, e, doc, ed);
    }

    /// `:recover` on the current buffer: deletes the journal left beside
    /// its file unread (`discard`), or says there is none; otherwise
    /// returns true, and the journal is to be read and replayed off the
    /// loop (`recovering.zig`), its answer given to `replayed`.
    pub fn recover(self: *Journals, io: Io, dir: Dir, ed: *Editor, discard: bool) bool {
        const path = ed.path orelse return false;
        const e = self.find(path) orelse return false;
        if (!e.left) {
            ed.message.set(true, "no journal is left beside \"{f}\"", .{Message.path(path)});
            return false;
        }
        var buf: [Dir.max_path_bytes]u8 = undefined;
        const where = journalPath(&buf, path);
        if (discard) {
            if (!deleteLeft(io, dir, ed, where)) return false;
            restart(e, &ed.doc);
            ed.message.set(false, "\"{f}\" deleted", .{Message.path(where)});
            return false;
        }
        ed.message.set(false, "reading \"{f}\"", .{Message.path(where)});
        return true;
    }

    /// What reading and replaying the current buffer's journal found
    /// (see `recover`), taken from the buffer's text as it is now: the
    /// replay goes in as one change, the old journal is deleted and the
    /// buffer keeps one of its own again, from the file's text. One
    /// written against other contents, or not a journal at all, is said
    /// and left as it is. Frees a replayed text with `gpa`.
    pub fn replayed(self: *Journals, gpa: std.mem.Allocator, io: Io, dir: Dir, ed: *Editor, answer: Answer) void {
        const path = ed.path.?;
        const e = self.find(path).?;
        var buf: [Dir.max_path_bytes]u8 = undefined;
        const where = journalPath(&buf, path);
        const outcome = switch (answer) {
            .failed => |err| return ed.message.set(true, "cannot read \"{f}\": {s}", .{ Message.path(where), fs.describe(err) }),
            .missing => {
                restart(e, &ed.doc);
                return ed.message.set(true, "no journal is left beside \"{f}\"", .{Message.path(path)});
            },
            .replayed => |r| r catch return ed.outOfMemory(),
        };
        const r = switch (outcome) {
            .not_journal, .other_version, .torn => return ed.message.set(true, "\"{f}\" is not a journal this caca can read; it is left as it is", .{Message.path(where)}),
            .other_text => return ed.message.set(true, "\"{f}\" was written against other contents than \"{f}\" has; it is left as it is", .{ Message.path(where), Message.path(path) }),
            .replayed => |r| r,
        };
        defer gpa.free(r.text);
        if (r.sets == 0) {
            if (!deleteLeft(io, dir, ed, where)) return;
            restart(e, &ed.doc);
            return ed.message.set(false, "\"{f}\" held no changes; deleted", .{Message.path(where)});
        }
        const base: header.Base = .of(ed.doc.text());
        replaceText(&ed.doc, r.text) catch return ed.outOfMemory();
        if (!deleteLeft(io, dir, ed, where)) return;
        // The replay is the first change of the journal kept from now on.
        e.left = false;
        e.stopped = false;
        e.base = base;
        e.appended = 0;
        self.write(io, dir, e, &ed.doc, ed);
        const damaged: []const u8 = if (r.rest) "; the rest of it was damaged" else "";
        ed.message.set(!e.stopped and r.rest, "replayed {d} change{s} from \"{f}\"; :w writes them{s}", .{ r.sets, if (r.sets == 1) "" else "s", Message.path(where), damaged });
    }

    /// The buffer keeps a journal of its own again, from its text now.
    fn restart(e: *Entry, doc: *Document) void {
        e.left = false;
        e.stopped = false;
        e.base = .of(doc.text());
        e.appended = 0;
        if (doc.applied) |*a| {
            a.clear(doc.gpa);
            a.lost = false;
        }
    }
};

fn journalPath(buf: *[Dir.max_path_bytes]u8, path: []const u8) []const u8 {
    // A path too long for its journal's name has none left beside it.
    return fs.journal.pathOf(buf, path) catch path;
}

fn leftBeside(io: Io, dir: Dir, path: []const u8) bool {
    var buf: [Dir.max_path_bytes]u8 = undefined;
    const where = fs.journal.pathOf(&buf, path) catch return false;
    dir.access(io, where, .{}) catch return false;
    return true;
}

/// Deletes the journal an earlier session left, or says why not.
fn deleteLeft(io: Io, dir: Dir, ed: *Editor, where: []const u8) bool {
    dir.deleteFile(io, where) catch |err| {
        ed.message.set(true, "cannot delete \"{f}\": {s}", .{ Message.path(where), fs.describe(err) });
        return false;
    };
    return true;
}

/// Replaces `doc`'s text with `new` as one change: the bytes between
/// what they start and end with alike.
fn replaceText(doc: *Document, new: []const u8) !void {
    const old = doc.text();
    const short = @min(old.len, new.len);
    const head = std.mem.indexOfDiff(u8, old[0..short], new[0..short]) orelse short;
    var tail: usize = 0;
    while (tail < short - head and old[old.len - 1 - tail] == new[new.len - 1 - tail]) tail += 1;
    const change: @import("../buffer.zig").Change = .{ .start = head, .end = old.len - tail, .text = new[head .. new.len - tail] };
    try doc.edit(&.{change}, &.{.at(@min(head, new.len - 1))}, 0);
}
