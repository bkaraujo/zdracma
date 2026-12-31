//! Driven port: what sums the totals by month again from the transactions and corrects those that differ, one ledger at a
//! time, each in its own transaction. The server does it over every ledger of the database; the standalone mode, over
//! those the user of the session writes in.
const Allocator = @import("std").mem.Allocator;

const Recount = @import("application/admin.zig").totals.Recount;

/// The keeper as its adapter gives it: `context` is the adapter's and goes back to it in each call.
pub const TotalsKeeper = struct {
    context: *anyopaque,
    recount_fn: *const fn (*anyopaque, Allocator) anyerror!Recount,

    /// An error leaves the ledgers already checked as they are, right.
    pub fn recount(self: TotalsKeeper, scratch: Allocator) !Recount {
        return self.recount_fn(self.context, scratch);
    }
};
