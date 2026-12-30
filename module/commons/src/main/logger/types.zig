const std = @import("std");

/// From the least to the most serious: `reaches` compares by this order. `off` is a threshold that lets nothing pass.
pub const LogLevel = enum {
    off,
    verbose,
    trace,
    debug,
    info,
    warn,
    @"error",
    fatal,

    pub fn label(self: LogLevel) []const u8 {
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

    pub fn color(self: LogLevel) []const u8 {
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
    pub fn reaches(self: LogLevel, threshold: LogLevel) bool {
        return threshold != .off and @intFromEnum(self) >= @intFromEnum(threshold);
    }
};
