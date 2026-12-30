//! Driven port: the ledger a change is decided on and written to. `replica` is the ledger as it is now; `write` keeps
//! the events of one change and applies them (the journal of the device, or the database of the standalone mode), or
//! answers why the change was not kept.
const std = @import("std");
const Allocator = std.mem.Allocator;

const ledgers = @import("domain/ledger/ledger.zig");
const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;

/// The book as its adapter gives it, which owns the replica: `context` goes back to it in each call.
pub const LedgerBook = struct {
    context: *anyopaque,
    replica_fn: *const fn (*anyopaque) *const replicas.Replica,
    write_fn: *const fn (*anyopaque, Allocator, []const events.Payload) anyerror!?Refusal,

    pub fn replica(self: LedgerBook) *const replicas.Replica {
        return self.replica_fn(self.context);
    }

    pub fn ledger(self: LedgerBook) *const ledgers.Ledger {
        return &self.replica().ledger;
    }

    /// Writes the events of one change and applies them; why, when they were not kept, and the ledger is then as it
    /// was. `scratch` is an arena.
    pub fn write(self: LedgerBook, scratch: Allocator, payloads: []const events.Payload) !?Refusal {
        return self.write_fn(self.context, scratch, payloads);
    }
};
