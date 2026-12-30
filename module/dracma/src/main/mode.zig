//! How `dracma` runs: its first argument, or else `dracma.mode` of `application.yaml`.

const std = @import("std");

/// What the process runs; the names are those the argument and `dracma.mode` take.
pub const Mode = enum {
    /// The HTTP API alone.
    server,
    /// The interface alone.
    client,
    /// The interface calls the use cases directly, with no HTTP service (`standalone.zig`).
    standalone,
};

/// The argument or `dracma.mode` names none of the modes.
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

/// The log file of a run: `dracma-standalone.log`, or `dracma-<mode>-YYYYmmdd-HHMMSS.log` with the `moment` the process
/// started (`YYYY-MM-DD HH:MM:SS`, more is ignored); without the time when `moment` is empty.
pub fn logName(arena: std.mem.Allocator, mode: Mode, moment: []const u8) ![]const u8 {
    if (mode == .standalone or moment.len < 19) return std.fmt.allocPrint(arena, "dracma-{t}.log", .{mode});
    return std.fmt.allocPrint(arena, "dracma-{t}-{s}{s}{s}-{s}{s}{s}.log", .{
        mode, moment[0..4], moment[5..7], moment[8..10], moment[11..13], moment[14..16], moment[17..19],
    });
}
