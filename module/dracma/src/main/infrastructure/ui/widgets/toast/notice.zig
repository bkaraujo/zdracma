//! The methods of `Notice`.
const std = @import("std");

const types = @import("infrastructure/ui/widgets/toast/types.zig");
const Notice = types.Notice;

/// How much of its time is left at `now`: 1 when it shows, 0 when it goes.
pub fn left(self: *const Notice, now: i64) f32 {
    const whole: f32 = @floatFromInt(@max(self.until - self.since, 1));
    return std.math.clamp(@as(f32, @floatFromInt(self.until - now)) / whole, 0, 1);
}
