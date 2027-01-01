// coverage: off
//! The methods of `SessionTotals`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Recount = @import("application/admin.zig").totals.Recount;
const TotalsKeeper = @import("application/admin.zig").TotalsKeeper;
const types = @import("infrastructure/persistence/totals_recount/types.zig");
const SessionTotals = types.SessionTotals;

pub fn keeper(self: *SessionTotals) TotalsKeeper {
    return .{ .context = self, .recount_fn = recount };
}

fn recount(context: *anyopaque, scratch: Allocator) anyerror!Recount {
    const self: *SessionTotals = @ptrCast(@alignCast(context));
    const conn = try self.directory.connection();
    var out: Recount = .{};

    const totals_recount = @import("infrastructure/persistence/totals_recount/totals_recount.zig");
    for (try totals_recount.listed(scratch, conn)) |key| {
        if (self.directory.holder) |holder| if (!holder.confirm()) return error.Unclaimed;
        totals_recount.corrected(scratch, conn, key, &out) catch |err| {
            conn.exec("rollback", &.{}) catch {};
            return err;
        };
    }
    return out;
}
