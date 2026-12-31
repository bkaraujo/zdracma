//! The types of `replication/replica`.
const std = @import("std");

const ledgers = @import("domain/ledger.zig");
const store = @import("domain/ledger.zig").transaction;
const events = @import("domain/replication/event.zig");
const memory_of = @import("domain/replication/replica/memory.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// Who wrote a transaction last.
pub const Stamp = struct { device: Id, hlc: u64 };

/// The ledger and the memory of the events that made it. Owns all it has.
pub const Replica = struct {
    ledger: ledgers.Ledger,
    /// Owns the maps.
    arena: std.heap.ArenaAllocator,
    /// The greatest key applied.
    last: events.Key = .{},
    applied: std.array_hash_map.Auto(Id, void) = .empty,
    /// Deleting wins over writing.
    deleted: std.array_hash_map.Auto(Id, void) = .empty,
    /// Where the legs of a deleted account go.
    redirects: std.array_hash_map.Auto(Id, Id) = .empty,
    stamps: std.array_hash_map.Auto(Id, Stamp) = .empty,
    seen: std.array_hash_map.Auto(Id, u64) = .empty,
    /// The queue of conflicts: out of the balances until the user resolves them.
    held: store.Transactions,

    pub const init = memory_of.init;
    pub const deinit = memory_of.deinit;
    pub const record = memory_of.record;
    pub const remember = memory_of.remember;
    pub const redirected = memory_of.redirected;
    pub const versions = memory_of.versions;
};
