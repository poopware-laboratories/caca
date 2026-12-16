//! The command line: what it can ask for (`command.zig`), how it is parsed
//! (`parse.zig`), the help text (`usage.zig`) and the version line
//! (`version.zig`).

const command = @import("cli/command.zig");

pub const Command = command.Command;
pub const Error = command.Error;
pub const describe = command.describe;
pub const parse = @import("cli/parse.zig").parse;
pub const usage = @import("cli/usage.zig").text;
pub const version = @import("cli/version.zig");

test {
    _ = command;
    _ = @import("cli/parse.zig");
    _ = @import("cli/usage.zig");
    _ = version;
}
