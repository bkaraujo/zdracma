//! How `dracma` runs: its first argument, or else `dracma.mode` of `application.yaml`.

const std = @import("std");
const yaml = @import("commons/lang/yaml.zig");

pub const Mode = enum {
    /// The HTTP API alone.
    server,
    /// The interface alone.
    client,
    /// Both in one process: the server runs while the interface is open.
    standalone,
};

pub const Error = error{UnknownMode};

/// The mode `argument` names; `default` without one.
pub fn parse(argument: ?[]const u8, default: Mode) Error!Mode {
    const name = argument orelse return default;
    return std.meta.stringToEnum(Mode, name) orelse error.UnknownMode;
}

/// `dracma.mode` of the configuration `text`; `standalone` when it does not say.
pub fn configured(arena: std.mem.Allocator, text: []const u8) !Mode {
    const document = try yaml.parse(arena, text) orelse return .standalone;
    const section = document.get("dracma") orelse return .standalone;
    const value = section.get("mode") orelse return .standalone;
    if (value != .string) return error.UnknownMode;
    return parse(value.string, .standalone);
}
