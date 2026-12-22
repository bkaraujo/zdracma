//! The facade of the Plano de contas screen that answers by calling the use case, with no HTTP: each call reads the
//! chart again from where it is kept, so what another writer changed is not overwritten; with a `cache`, only the first.
//! It reads the accounts alone, never the transactions.
const std = @import("std");
const Allocator = std.mem.Allocator;

const use_cases = @import("application/usecases/ledger_use_case.zig");
const Id = @import("domain/shared/id.zig").Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const facades = @import("infrastructure/ui/screens/facade/chart_facade.zig");
const caches = @import("infrastructure/ui/screens/facade/local/cache.zig");

pub const LocalChartFacade = struct {
    pub const Cache = caches.Cache;

    gpa: Allocator,
    use_case: use_cases.LedgerUseCase,
    /// Shared with the facade of the entries: each part of the ledger is loaded once.
    cache: ?*Cache = null,

    /// Valid while `self` is.
    pub fn facade(self: *LocalChartFacade) facades.ChartFacade {
        return .{ .context = self, .list_fn = list, .create_fn = create, .change_fn = change, .freeze_fn = freeze, .remove_fn = remove };
    }

    fn fresh(context: *anyopaque) !*LocalChartFacade {
        const self: *LocalChartFacade = @ptrCast(@alignCast(context));
        const cache = self.cache orelse {
            try self.use_case.loadChart(self.gpa);
            return self;
        };
        if (!cache.valid(&cache.chart)) {
            try self.use_case.loadChart(self.gpa);
            cache.mark(&cache.chart);
        }
        return self;
    }

    /// A write that fails may have left the ledger ahead of where it is kept.
    fn kept(self: *LocalChartFacade, answer: anyerror!?Refusal) anyerror!?Refusal {
        if (answer) |_| {} else |_| if (self.cache) |cache| cache.drop();
        return answer;
    }

    fn list(context: *anyopaque, scratch: Allocator) anyerror![]const facades.Entry {
        return (try fresh(context)).use_case.chart(scratch);
    }

    fn create(context: *anyopaque, scratch: Allocator, spec: facades.Spec) anyerror!?Refusal {
        const self = try fresh(context);
        return self.kept(self.use_case.create(scratch, spec));
    }

    fn change(context: *anyopaque, scratch: Allocator, spec: facades.Spec) anyerror!?Refusal {
        const self = try fresh(context);
        return self.kept(self.use_case.change(scratch, spec));
    }

    fn freeze(context: *anyopaque, id: Id, inactive: bool) anyerror!?Refusal {
        const self = try fresh(context);
        return self.kept(self.use_case.freeze(id, inactive));
    }

    fn remove(context: *anyopaque, scratch: Allocator, id: Id) anyerror!?Refusal {
        const self = try fresh(context);
        return self.kept(self.use_case.remove(scratch, id));
    }
};
