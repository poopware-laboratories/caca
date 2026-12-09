//! The crash journal: every change set made to a document, appended to a
//! file beside it, so a crash of any kind loses at most the last one.
//! `journal/header.zig`: what starts a journal, the text it applies to;
//! `journal/record.zig`: one change set in the journal's bytes, and back.

pub const header = @import("journal/header.zig");
pub const record = @import("journal/record.zig");

test {
    _ = header;
    _ = record;
    _ = @import("journal/header_test.zig");
    _ = @import("journal/record_test.zig");
    _ = @import("journal/record_random_test.zig");
}
