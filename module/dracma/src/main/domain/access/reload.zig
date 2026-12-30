//! The pause between two reloads (F5) of a session in the server mode: a reload reads everything the screen shows, so a
//! key pressed again and again would keep the server busy with one user. How long it lasts is of the server, for
//! everyone: `dracma.server.session.reload_pause_s`, or what an administrator kept in Administração.
const std = @import("std");

const Limit = @import("domain/shared/limit.zig").Limit;
const refusals = @import("domain/shared/refusal.zig");
const Refusal = refusals.Refusal;

/// In seconds.
pub const pause = Limit.of(.{ .id = "session.reload_pause", .min = 1, .max = 60 });
/// The pause where nothing says another.
pub const default_s: u32 = 5;

/// The pause typed, in whole seconds, or why it is not one.
pub fn typed(text: []const u8) refusals.Outcome(u32) {
    const seconds = std.fmt.parseInt(u32, std.mem.trim(u8, text, " "), 10) catch return .{ .refused = invalid };
    return if (pause.holds(seconds)) .{ .done = seconds } else .{ .refused = invalid };
}

/// How long until the next reload may come, for a session that last reloaded at `last_ms`; 0 when it may now.
pub fn left(last_ms: ?i64, now_ms: i64, pause_s: u32) i64 {
    const last = last_ms orelse return 0;
    return @max(last + @as(i64, pause_s) * std.time.ms_per_s - now_ms, 0);
}

/// The refusal of a reload that came `left_ms` too soon; the seconds begun count whole.
pub fn wait(left_ms: i64) Refusal {
    const seconds = @divTrunc(left_ms + std.time.ms_per_s - 1, std.time.ms_per_s);
    return Refusal.rule("shell.reload.wait").with("seconds", .{ .plain = @intCast(seconds) });
}

/// The refusal of a pause that is no whole number or is out of `pause`, whose ends it tells.
const invalid = Refusal.validation("admin.reload.pause.invalid")
    .with("min", .{ .plain = pause.min })
    .with("max", .{ .plain = pause.max });
