//! The types of `health/process`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const std = @import("std");

const logger = @import("commons/logger.zig");
const process = @import("infrastructure/health/process/process.zig");

/// What is known of the process since it started; the probe of each mode adds the rest to its `sample`.
pub const Process = struct {
    io: std.Io,
    /// Milliseconds of the monotonic clock when it started.
    started_ms: i64,
    /// `DD/MM/YYYY HH:MM`.
    started_text: [16]u8,
    /// The warnings and errors of the log, where the mode keeps them.
    recent: ?*logger.RecentChannel = null,

    pub const begin = process.begin;
    pub const sample = process.sample;
    pub const notices = process.notices;
    pub const minuteAgo = process.minuteAgo;
    pub const clock = process.clock;
    pub const now = process.now;
};
