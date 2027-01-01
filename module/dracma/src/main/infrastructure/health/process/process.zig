//! The methods of `Process`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const health = @import("application/admin.zig").health;
const logger = @import("commons/logger.zig");
const measures = @import("infrastructure/health/process/measures.zig");
const types = @import("infrastructure/health/process/types.zig");
const Process = types.Process;

/// The process, started now.
// coverage: off
pub fn begin(io: std.Io, recent: ?*logger.RecentChannel) Process {
    var made: Process = .{ .io = io, .started_ms = measures.monotonicMs(io), .started_text = undefined, .recent = recent };
    const moment = measures.localMoment(io, 0);
    made.started_text = measures.startedText(&moment);
    return made;
}

/// The process, the database left to the probe of the mode.
// coverage: off
pub fn sample(self: *const Process, scratch: Allocator, mode: health.Mode) Allocator.Error!health.Sample {
    const moment = measures.localMoment(self.io, 0);
    return .{
        .mode = mode,
        .version = @import("build_version").text,
        .now = try scratch.dupe(u8, moment[11..19]),
        .started = try scratch.dupe(u8, &self.started_text),
        .uptime_ms = measures.monotonicMs(self.io) - self.started_ms,
        .rss_bytes = measures.rss(self.io),
        .notices = try self.notices(scratch),
    };
}

/// The recent warnings and errors, the newest first.
pub fn notices(self: *const Process, scratch: Allocator) Allocator.Error![]const health.Notice {
    const recent = self.recent orelse return &.{};
    const entries = try scratch.create([logger.recent_capacity]logger.RecentEntry);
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
    const moment = measures.localMoment(self.io, ms_ago);
    return scratch.dupe(u8, moment[11..16]);
}

/// The local time, `DD/MM/YYYY HH:MM`, for what tells when it ran.
pub fn clock(self: *const Process) @import("application/admin.zig").Clock {
    return .{ .context = self, .now_fn = now };
}

// coverage: off
pub fn now(context: *const anyopaque) [16]u8 {
    const self: *const Process = @ptrCast(@alignCast(context));
    return measures.startedText(&measures.localMoment(self.io, 0));
}
