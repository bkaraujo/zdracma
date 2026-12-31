//! Writes the last recalculation of the totals as the screen shows it.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("application/admin/totals/types.zig");

/// `done` as it shows at `now`: `hoje, 09:05`, or the day of another one. The texts live in `scratch`.
pub fn shown(scratch: Allocator, done: types.Done, now: types.Moment) !types.Shown {
    const decimal = @import("application/admin/health/values.zig").decimal;
    const messages = @import("domain/shared.zig").messages;
    const time: []const u8 = try scratch.dupe(u8, done.at[11..]);
    const today = std.mem.eql(u8, done.at[0..10], now[0..10]);
    return .{
        .when = if (today)
            try messages.fill(scratch, "admin.totals.today", &.{.{ .name = "time", .value = .{ .text = time } }})
        else
            try std.fmt.allocPrint(scratch, "{s}, {s}", .{ done.at[0..10], time }),
        .ledgers = try std.fmt.allocPrint(scratch, "{d}", .{done.found.ledgers}),
        .fixed = try std.fmt.allocPrint(scratch, "{d}", .{done.found.fixed}),
        .duration = try std.fmt.allocPrint(scratch, "{s} s", .{try decimal(scratch, @divTrunc(done.lasted_ms + 5, 10))}),
        .wrong = done.found.fixed > 0,
    };
}
