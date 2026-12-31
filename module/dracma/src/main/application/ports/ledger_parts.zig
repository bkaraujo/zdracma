//! Driven port: what a screen shows of a ledger, read where the ledger is kept (`Part` of `shared_ledger.zig`): the chart,
//! the month closed, the totals of its months and the transactions it lists, never the ledger whole. Only to be read:
//! what comes is not changed nor kept.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Part = @import("application/ports/shared_ledger.zig").Part;
const replicas = @import("domain/replication/replica.zig");
const Id = @import("domain/shared.zig").id.Id;

/// The reader as its adapter gives it: `context` is the adapter's and goes back to it in each call.
pub const LedgerParts = struct {
    context: *anyopaque,
    read_fn: *const fn (*anyopaque, Allocator, Id, Part) anyerror!replicas.Replica,

    /// What `part` says of the ledger `id`; the caller closes it, or `gpa` is an arena.
    pub fn read(self: LedgerParts, gpa: Allocator, id: Id, part: Part) !replicas.Replica {
        return self.read_fn(self.context, gpa, id, part);
    }
};
