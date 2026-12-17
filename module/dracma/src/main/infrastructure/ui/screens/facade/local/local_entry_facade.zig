//! The facade of the Extrato and of Lançar that answers by calling the use case, with no HTTP: each call reads the chart
//! and the transactions again from where they are kept, so what another writer changed is not overwritten; with a
//! `cache`, only the first.
const std = @import("std");
const Allocator = std.mem.Allocator;

const facades = @import("infrastructure/ui/screens/facade/entry_facade.zig");
const creation = @import("domain/ledger/create.zig");
const reversals = @import("domain/ledger/reversal.zig");
const updates = @import("domain/ledger/update.zig");
const Id = @import("domain/shared/id.zig").Id;
const Cache = @import("infrastructure/ui/screens/facade/local/cache.zig").Cache;
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const use_cases = @import("application/usecases/ledger_use_case.zig");

pub const LocalEntryFacade = struct {
    gpa: Allocator,
    use_case: use_cases.LedgerUseCase,
    /// Shared with the facade of the chart: the transactions are loaded, with the chart, when first asked for.
    cache: ?*Cache = null,

    /// Valid while `self` is.
    pub fn facade(self: *LocalEntryFacade) facades.EntryFacade {
        return .{ .context = self, .list_fn = list, .create_fn = create, .change_fn = change, .reverse_fn = reverse, .remove_fn = remove };
    }

    fn fresh(context: *anyopaque) !*LocalEntryFacade {
        const self: *LocalEntryFacade = @ptrCast(@alignCast(context));
        if (self.cache) |cache| {
            if (cache.valid(&cache.transactions)) return self;
            try self.use_case.loadLedger(self.gpa);
            cache.mark(&cache.chart);
            cache.mark(&cache.transactions);
            return self;
        }
        try self.use_case.loadLedger(self.gpa);
        return self;
    }

    /// A write that fails may have left the ledger ahead of where it is kept.
    fn kept(self: *LocalEntryFacade, answer: anyerror!?Refusal) anyerror!?Refusal {
        if (answer) |_| {} else |_| if (self.cache) |cache| cache.drop();
        return answer;
    }

    fn list(context: *anyopaque, _: Allocator) anyerror!facades.Entries {
        return (try fresh(context)).use_case.listing();
    }

    fn create(context: *anyopaque, scratch: Allocator, spec: creation.CreateSpec) anyerror!?Refusal {
        const self = try fresh(context);
        return self.kept(self.use_case.createTransaction(scratch, spec));
    }

    fn change(context: *anyopaque, scratch: Allocator, spec: updates.UpdateSpec) anyerror!?Refusal {
        const self = try fresh(context);
        return self.kept(self.use_case.changeTransaction(scratch, spec));
    }

    fn reverse(context: *anyopaque, scratch: Allocator, spec: reversals.ReverseSpec) anyerror!?Refusal {
        const self = try fresh(context);
        return self.kept(self.use_case.reverseTransaction(scratch, spec));
    }

    fn remove(context: *anyopaque, id: Id) anyerror!?Refusal {
        const self = try fresh(context);
        return self.kept(self.use_case.removeTransaction(id));
    }
};
