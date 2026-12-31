//! The recalculation of the totals over memory, for the tests: what it finds, or that it fails, and a clock standing still.
const Allocator = @import("std").mem.Allocator;

const totals = @import("application/admin.zig").totals;
const Recounts = @import("application/usecases/recounts.zig").Recounts;

pub const MemoryTotals = struct {
    found: totals.Recount = .{ .ledgers = 3 },
    fails: bool = false,
    now: totals.Moment = "30/12/2026 09:05".*,

    /// Valid while `self` is.
    pub fn recounts(self: *MemoryTotals) Recounts {
        return .{ .keeper = .{ .context = self, .recount_fn = recount }, .clock = .{ .context = self, .now_fn = nowOf } };
    }

    fn recount(context: *anyopaque, _: Allocator) anyerror!totals.Recount {
        const self: *MemoryTotals = @ptrCast(@alignCast(context));
        return if (self.fails) error.ConnectionLost else self.found;
    }

    fn nowOf(context: *const anyopaque) totals.Moment {
        const self: *const MemoryTotals = @ptrCast(@alignCast(context));
        return self.now;
    }
};
