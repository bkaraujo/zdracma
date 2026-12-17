//! How `dracma` runs: its first argument, or else `dracma.mode` of `application.yaml`.

const std = @import("std");

pub const Mode = enum {
    /// The HTTP API alone.
    server,
    /// The interface alone.
    client,
    /// The interface calls the use cases directly, with no HTTP service (`standalone.zig`).
    standalone,
};

pub const Error = error{UnknownMode};

/// The mode `argument` names; `default` without one, or with an empty one (an IDE passes `""` when none is set).
pub fn parse(argument: ?[]const u8, default: Mode) Error!Mode {
    const name = argument orelse return default;
    if (name.len == 0) return default;
    return std.meta.stringToEnum(Mode, name) orelse error.UnknownMode;
}

/// `dracma.mode` of the configuration `text`; `standalone` when it does not say.
pub fn configured(arena: std.mem.Allocator, text: []const u8) !Mode {
    const yaml = @import("commons/lang/yaml.zig");
    const document = try yaml.parse(arena, text) orelse return .standalone;
    const section = document.get("dracma") orelse return .standalone;
    const value = section.get("mode") orelse return .standalone;
    if (value != .string) return error.UnknownMode;
    return parse(value.string, .standalone);
}
