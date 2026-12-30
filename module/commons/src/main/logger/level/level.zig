//! The functions of `LogLevel`: how a level is written in a line, and which messages it lets pass.
const types = @import("logger/level/types.zig");

pub fn label(self: types.LogLevel) []const u8 {
    return switch (self) {
        .off => "OFF    ",
        .verbose => "VERBOSE",
        .trace => "TRACE  ",
        .debug => "DEBUG  ",
        .info => "INFO   ",
        .warn => "WARN   ",
        .@"error" => "ERROR  ",
        .fatal => "FATAL  ",
    };
}

pub fn color(self: types.LogLevel) []const u8 {
    return switch (self) {
        .off => "\x1b[0m",
        .verbose, .trace => "\x1b[38;2;255;0;255m",
        .debug => "\x1b[38;2;59;142;234m",
        .info => "\x1b[38;2;37;217;107m",
        .warn => "\x1b[38;2;244;208;63m",
        .@"error", .fatal => "\x1b[38;2;241;76;76m",
    };
}

/// Whether a message of this level passes `threshold`: `off` silences everything.
pub fn reaches(self: types.LogLevel, threshold: types.LogLevel) bool {
    return threshold != .off and @backingInt(self) >= @backingInt(threshold);
}
