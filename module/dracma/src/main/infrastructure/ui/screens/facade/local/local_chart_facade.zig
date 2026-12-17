//! The facade of the Plano de contas screen that answers by calling the use case, with no HTTP: each call reads the
//! chart again from where it is kept, so what another writer changed is not overwritten.
const std = @import("std");
const Allocator = std.mem.Allocator;

const facades = @import("infrastructure/ui/screens/facade/chart_facade.zig");
const Id = @import("domain/shared/id.zig").Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const use_cases = @import("application/usecases/ledger_use_case.zig");

pub const LocalChartFacade = struct {
    gpa: Allocator,
    use_case: use_cases.LedgerUseCase,

    /// Valid while `self` is.
    pub fn facade(self: *LocalChartFacade) facades.ChartFacade {
        return .{ .context = self, .list_fn = list, .create_fn = create, .change_fn = change, .freeze_fn = freeze, .remove_fn = remove };
    }

    fn fresh(context: *anyopaque) !*LocalChartFacade {
        const self: *LocalChartFacade = @ptrCast(@alignCast(context));
        try self.use_case.loadChart(self.gpa);
        return self;
    }

    fn list(context: *anyopaque, scratch: Allocator) anyerror![]const facades.Entry {
        return (try fresh(context)).use_case.chart(scratch);
    }

    fn create(context: *anyopaque, scratch: Allocator, spec: facades.Spec) anyerror!?Refusal {
        return (try fresh(context)).use_case.create(scratch, spec);
    }

    fn change(context: *anyopaque, scratch: Allocator, spec: facades.Spec) anyerror!?Refusal {
        return (try fresh(context)).use_case.change(scratch, spec);
    }

    fn freeze(context: *anyopaque, id: Id, inactive: bool) anyerror!?Refusal {
        return (try fresh(context)).use_case.freeze(id, inactive);
    }

    fn remove(context: *anyopaque, scratch: Allocator, id: Id) anyerror!?Refusal {
        return (try fresh(context)).use_case.remove(scratch, id);
    }
};
