const std = @import("std");

const types = @import("logger/types.zig");
const LogLevel = types.LogLevel;

test "every level has a label of the same width" {
    for (std.enums.values(LogLevel)) |level| {
        try std.testing.expectEqual(7, level.label().len);
    }
}

test "labels name the level" {
    try std.testing.expectEqualStrings("OFF    ", LogLevel.off.label());
    try std.testing.expectEqualStrings("VERBOSE", LogLevel.verbose.label());
    try std.testing.expectEqualStrings("TRACE  ", LogLevel.trace.label());
    try std.testing.expectEqualStrings("DEBUG  ", LogLevel.debug.label());
    try std.testing.expectEqualStrings("INFO   ", LogLevel.info.label());
    try std.testing.expectEqualStrings("WARN   ", LogLevel.warn.label());
    try std.testing.expectEqualStrings("ERROR  ", LogLevel.@"error".label());
    try std.testing.expectEqualStrings("FATAL  ", LogLevel.fatal.label());
}

test "colors group the levels" {
    try std.testing.expectEqualStrings("\x1b[0m", LogLevel.off.color());
    try std.testing.expectEqualStrings(LogLevel.verbose.color(), LogLevel.trace.color());
    try std.testing.expectEqualStrings(LogLevel.@"error".color(), LogLevel.fatal.color());
    try std.testing.expect(!std.mem.eql(u8, LogLevel.debug.color(), LogLevel.info.color()));
    try std.testing.expect(!std.mem.eql(u8, LogLevel.info.color(), LogLevel.warn.color()));
    try std.testing.expect(!std.mem.eql(u8, LogLevel.warn.color(), LogLevel.@"error".color()));
}
