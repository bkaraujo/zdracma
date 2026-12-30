//! How long the bytes of one request may take to arrive as a whole. The limit of each read alone lets a client send a
//! byte now and then and hold a connection for days; this one gives the request `grace_ms`, and more as its body arrives.
const std = @import("std");

const clock = @import("clock.zig");

/// Each of these many bytes that arrived gives the request one millisecond more: a client slower than this, in KB/s, on
/// average is cut once the grace is over.
const bytes_per_ms = 8;

/// The time given to one request: `grace_ms` from `began_ms`, plus what the bytes `received` so far earned.
pub const Pace = struct {
    /// 0 is no limit.
    grace_ms: u32 = 0,
    began_ms: i64 = 0,
    received: u64 = 0,

    /// The request starts to arrive now.
    pub fn start(grace_ms: u32) Pace {
        return .{ .grace_ms = grace_ms, .began_ms = clock.millis() };
    }

    pub fn late(self: *const Pace) bool {
        return self.grace_ms != 0 and self.left() == 0;
    }

    /// The wait of the next read: `timeout_ms` (0 is no limit), or less when the request has less time than that; null
    /// when it has none.
    pub fn wait(self: *const Pace, timeout_ms: u32) ?u32 {
        if (self.grace_ms == 0) return timeout_ms;
        const left_ms = self.left();
        if (left_ms == 0) return null;
        return if (timeout_ms == 0) left_ms else @min(timeout_ms, left_ms);
    }

    fn left(self: *const Pace) u32 {
        const allowed: i64 = @intCast(@min(self.grace_ms + self.received / bytes_per_ms, std.math.maxInt(u32)));
        return @intCast(@max(allowed - (clock.millis() - self.began_ms), 0));
    }
};
