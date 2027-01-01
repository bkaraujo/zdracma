//! The functions of `health/process`.
const std = @import("std");

/// `YYYY-MM-DD HH:MM:SS.uuuuuu` → `DD/MM/YYYY HH:MM`.
pub fn startedText(moment: *const [26]u8) [16]u8 {
    return moment[8..10].* ++ "/".* ++ moment[5..7].* ++ "/".* ++ moment[0..4].* ++ " ".* ++ moment[11..16].*;
}

/// The bytes resident of `/proc/self/statm` (its second number, in pages); null when it does not read.
pub fn rssOf(statm: []const u8, page_size: usize) ?u64 {
    var fields = std.mem.tokenizeAny(u8, statm, " \n");
    _ = fields.next() orelse return null;
    const resident = std.fmt.parseInt(u64, fields.next() orelse return null, 10) catch return null;
    return resident * page_size;
}

/// Milliseconds of the monotonic clock, the one of the sessions and of the meter of the HTTP.
// coverage: off
pub fn monotonicMs(io: std.Io) i64 {
    return @intCast(@divTrunc(std.Io.Clock.awake.now(io).nanoseconds, std.time.ns_per_ms));
}

/// The local time `ms_ago` milliseconds before now, as the log writes it.
// coverage: off
pub fn localMoment(io: std.Io, ms_ago: i64) [26]u8 {
    const now = std.Io.Clock.real.now(io).nanoseconds - @as(i96, ms_ago) * std.time.ns_per_ms;
    const seconds: i64 = @intCast(@divFloor(now, std.time.ns_per_s));
    var out: [26]u8 = @splat('0');

    const logger = @import("commons/logger.zig");
    const written = logger.formatMoment(seconds, 0, &out);
    if (written.len < out.len) @memset(out[written.len..], '0');
    return out;
}

/// The memory resident of the process; null where `/proc` does not tell it.
// coverage: off
pub fn rss(io: std.Io) ?u64 {
    var buffer: [128]u8 = undefined;
    const text = std.Io.Dir.cwd().readFile(io, "/proc/self/statm", &buffer) catch return null;
    return rssOf(text, std.heap.pageSize());
}
