//! The recalculation of the totals by month (Administração, Manutenção): what it found, and how the screen shows the last
//! one, ready: when it ran, the ledgers checked, the sums corrected and how long it took. A sum corrected means that
//! something changed the transactions without keeping their totals, which deserves a look.
const std = @import("std");
const Allocator = std.mem.Allocator;

/// What a recalculation did: the ledgers checked, and the sums of an account in a month that differed from the legs.
pub const Recount = struct { ledgers: u32 = 0, fixed: u32 = 0 };

/// A local moment, `DD/MM/YYYY HH:MM`.
pub const Moment = [16]u8;

/// A recalculation that ended.
pub const Done = struct { found: Recount, at: Moment, lasted_ms: i64 };

/// The last recalculation, ready to show.
pub const Shown = struct {
    when: []const u8,
    ledgers: []const u8,
    fixed: []const u8,
    duration: []const u8,
    /// Some sum was wrong.
    wrong: bool,
};

/// `done` as it shows at `now`: `hoje, 09:05`, or the day of another one. The texts live in `scratch`.
pub fn shown(scratch: Allocator, done: Done, now: Moment) !Shown {
    const messages = @import("domain/shared.zig").messages;
    const decimal = @import("domain/admin/health.zig").decimal;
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
