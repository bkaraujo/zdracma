//! What every probe of the health measures of the process itself (`domain/admin/health.zig`): the version the build
//! wrote into the binary (`git describe`), when it started and for how long it runs, the memory it holds (the RSS of
//! `/proc/self/statm`) and the recent warnings and errors of the log (`commons/logger/recent_channel.zig`). The times
//! are told in local time, as the log tells them.
const std = @import("std");
const Allocator = std.mem.Allocator;

const recents = @import("commons/logger/recent_channel.zig");
const health = @import("domain/admin/health.zig");

/// What is known of the process since it started; the probe of each mode adds the rest to its `sample`.
pub const Process = struct {
    io: std.Io,
    /// Milliseconds of the monotonic clock when it started.
    started_ms: i64,
    /// `DD/MM/YYYY HH:MM`.
    started_text: [16]u8,
    /// The warnings and errors of the log, where the mode keeps them.
    recent: ?*recents.RecentChannel = null,

    /// The process, started now.
    // coverage: off
    pub fn begin(io: std.Io, recent: ?*recents.RecentChannel) Process {
        var made: Process = .{ .io = io, .started_ms = monotonicMs(io), .started_text = undefined, .recent = recent };
        const moment = localMoment(io, 0);
        made.started_text = startedText(&moment);
        return made;
    }

    /// The process, the database left to the probe of the mode.
    // coverage: off
    pub fn sample(self: *const Process, scratch: Allocator, mode: health.Mode) Allocator.Error!health.Sample {
        const moment = localMoment(self.io, 0);
        return .{
            .mode = mode,
            .version = @import("build_version").text,
            .now = try scratch.dupe(u8, moment[11..19]),
            .started = try scratch.dupe(u8, &self.started_text),
            .uptime_ms = monotonicMs(self.io) - self.started_ms,
            .rss_bytes = rss(self.io),
            .notices = try self.notices(scratch),
        };
    }

    /// The recent warnings and errors, the newest first.
    pub fn notices(self: *const Process, scratch: Allocator) Allocator.Error![]const health.Notice {
        const recent = self.recent orelse return &.{};
        const entries = try scratch.create([recents.capacity]recents.Entry);
        const kept = recent.recent(entries);
        const out = try scratch.alloc(health.Notice, kept);
        for (out, entries[0..kept]) |*notice, *entry| notice.* = .{
            .time = try scratch.dupe(u8, &entry.time),
            .level = if (entry.level == .warn) .warning else .failure,
            .origin = try scratch.dupe(u8, entry.scope()),
            .text = try scratch.dupe(u8, entry.message()),
        };
        return out;
    }

    /// `HH:MM` of the moment `ms_ago` milliseconds before now, for a minute of the meter.
    // coverage: off
    pub fn minuteAgo(self: *const Process, scratch: Allocator, ms_ago: i64) Allocator.Error![]const u8 {
        const moment = localMoment(self.io, ms_ago);
        return scratch.dupe(u8, moment[11..16]);
    }

    /// The local time, `DD/MM/YYYY HH:MM`, for what tells when it ran.
    pub fn clock(self: *const Process) @import("application/usecases/recounts.zig").Clock {
        return .{ .context = self, .now_fn = now };
    }

    // coverage: off
    fn now(context: *const anyopaque) [16]u8 {
        const self: *const Process = @ptrCast(@alignCast(context));
        return startedText(&localMoment(self.io, 0));
    }
};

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
fn localMoment(io: std.Io, ms_ago: i64) [26]u8 {
    const core = @import("commons/logger/core.zig");
    const now = std.Io.Clock.real.now(io).nanoseconds - @as(i96, ms_ago) * std.time.ns_per_ms;
    const seconds: i64 = @intCast(@divFloor(now, std.time.ns_per_s));
    var out: [26]u8 = @splat('0');
    const written = core.formatMoment(seconds, 0, &out);
    if (written.len < out.len) @memset(out[written.len..], '0');
    return out;
}

/// The memory resident of the process; null where `/proc` does not tell it.
// coverage: off
fn rss(io: std.Io) ?u64 {
    var buffer: [128]u8 = undefined;
    const text = std.Io.Dir.cwd().readFile(io, "/proc/self/statm", &buffer) catch return null;
    return rssOf(text, std.heap.pageSize());
}
