//! The console channel: writes each line to the standard error; in a test binary, nowhere, so the build stays quiet.

const std = @import("std");
const builtin = @import("builtin");

const types = @import("logger/channel/types.zig");

/// The channel the logger starts with; it has no state.
pub const console: types.Channel = .{ .write_fn = &writeLine };

fn writeLine(_: ?*anyopaque, line: []const u8) void {
    if (comptime builtin.is_test) return;
    std.debug.print("{s}\n", .{line});
}
