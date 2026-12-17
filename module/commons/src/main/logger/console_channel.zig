//! The console channel: writes each line to the standard error.

const std = @import("std");

const channel = @import("logger/channel.zig");

pub const console: channel.Channel = .{ .write_fn = &writeLine };

fn writeLine(_: ?*anyopaque, line: []const u8) void {
    std.debug.print("{s}\n", .{line});
}
