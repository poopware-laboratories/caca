//! The crash journal of every buffer with a file (`fs/journal.zig`):
//! created on its first change, from the text before it; appended to
//! with each change set its document applied (undo and redo included);
//! started again from the saved text once a save is in; removed when
//! the buffer is closed or the editor quits; kept, closed, when the
//! session ends any other way, for a later start to find. A journal
//! that cannot be written is said once and editing goes on, unjournaled
//! until the next save. Shell code: it writes files.

const std = @import("std");
const fs = @import("../fs.zig");
const header = @import("../journal.zig").header;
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
            e.stopped = false;
            e.appended = 0;
        } else if (doc.applied) |*a| {
            // Already in the journal, unless it stopped.
            a.clear(ed.gpa);
            e.appended = 0;
        }
        self.write(io, dir, e, doc, ed);
    }
};
