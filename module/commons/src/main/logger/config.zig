//! Logger configuration from environment variables.
//!
//!     DRACMA_LOG_LEVEL=debug                 the global level
//!     DRACMA_LOG_LEVEL_COMMONS_UUID=trace    the level of the scope `commons.uuid` (and of what is under it)
//!
//! Levels are case-insensitive (`warning` is `warn`). In a scope name `_` stands for the `.` that shells cannot hold.

const std = @import("std");

const filter_module = @import("logger/filter.zig");
const types = @import("logger/types.zig");
const LogLevel = types.LogLevel;

/// The variable of the global level; with `_` and a scope after it, the one of that scope.
pub const prefix = "DRACMA_LOG_LEVEL";

/// What became of an environment variable. `ignored`: it is not of the logger; `invalid`: it is, but its level is
/// unknown or its scope can't be set.
pub const Outcome = enum { ignored, applied, invalid };

pub fn parseLevel(text: []const u8) ?LogLevel {
    var buffer: [16]u8 = undefined;
    if (text.len > buffer.len) return null;
    const lower = std.ascii.lowerString(&buffer, text);
    if (std.mem.eql(u8, lower, "warning")) return .warn;
    return std.meta.stringToEnum(LogLevel, lower);
}

/// The scope an environment suffix names: `COMMONS_UUID` is `commons.uuid`; empty when it does not fit `out`.
pub fn scopeOf(suffix: []const u8, out: []u8) []const u8 {
    if (suffix.len > out.len) return "";
    for (suffix, 0..) |letter, index| {
        out[index] = if (letter == '_') '.' else std.ascii.toLower(letter);
    }
    return out[0..suffix.len];
}

/// Applies one environment variable to the filter, if it is one of the logger's.
pub fn entry(filter: *filter_module.LogFilter, name: []const u8, value: []const u8) Outcome {
    if (!std.mem.startsWith(u8, name, prefix)) return .ignored;
    const rest = name[prefix.len..];
    if (rest.len != 0 and rest[0] != '_') return .ignored;
    const level = parseLevel(value) orelse return .invalid;
    if (rest.len == 0) {
        filter.setGlobal(level);
        return .applied;
    }
    var buffer: [128]u8 = undefined;
    const scope = scopeOf(rest[1..], &buffer);
    if (scope.len == 0) return .invalid;
    filter.setScope(scope, level) catch return .invalid;
    return .applied;
}
