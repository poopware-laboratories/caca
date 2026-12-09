//! The real terminal, the only code that touches it: `term/attr.zig`
//! (reading and setting its settings), `term/raw.zig` (the
//! raw-mode settings), `term/modes.zig` (the modes entered and left) and
//! `term/tty.zig` (raw mode, size, input waits and resizes; POSIX only);
//! `term/pty_test.zig`, a pseudo-terminal for tests.

pub const attr = @import("term/attr.zig");
pub const raw = @import("term/raw.zig");
pub const modes = @import("term/modes.zig");
pub const tty = @import("term/tty.zig");

pub const Tty = tty.Tty;
pub const Size = tty.Size;

/// A pseudo-terminal for the tests of code that runs the terminal from
/// outside `term/` (`app/supervising_test.zig`); tests only.
pub const TestPty = if (@import("builtin").is_test) @import("term/pty_test.zig").Pty else void;

test {
    _ = attr;
    _ = raw;
    _ = modes;
    _ = tty;
}
