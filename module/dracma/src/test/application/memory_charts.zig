//! The port `ChartRepository` over memory, for the tests: the chart of `domain/fixture.zig`, or a failure.
const std = @import("std");
const Allocator = std.mem.Allocator;

const repositories = @import("application/ports/chart_repository.zig");
const charts = @import("domain/ledger/chart.zig");
const Id = @import("domain/shared/id.zig").Id;

pub const MemoryCharts = struct {
    loads: u32 = 0,
    fail: bool = false,
    /// Only the writes fail: the chart loads.
    fail_save: bool = false,
    /// What `save` and `remove` were asked, in order.
    saved: u32 = 0,
    removed: u32 = 0,
    /// Every account is pointed at this many times.
    used: u64 = 0,

    pub fn repository(self: *MemoryCharts) repositories.ChartRepository {
        return .{ .context = self, .load_fn = load, .save_fn = save, .remove_fn = remove, .uses_fn = uses };
    }

    fn load(context: *anyopaque, gpa: Allocator) anyerror!charts.Chart {
        const self: *MemoryCharts = @ptrCast(@alignCast(context));
        self.loads += 1;
        if (self.fail) return error.NoDatabase;

        const fixture = @import("../domain/fixture.zig");
        return fixture.chart(gpa);
    }

    fn save(context: *anyopaque, _: charts.Account) anyerror!void {
        const self: *MemoryCharts = @ptrCast(@alignCast(context));
        if (self.fail or self.fail_save) return error.NoDatabase;
        self.saved += 1;
    }

    fn remove(context: *anyopaque, _: Id) anyerror!void {
        const self: *MemoryCharts = @ptrCast(@alignCast(context));
        self.removed += 1;
    }

    fn uses(context: *anyopaque, _: Id) anyerror!u64 {
        const self: *MemoryCharts = @ptrCast(@alignCast(context));
        return self.used;
    }
};
