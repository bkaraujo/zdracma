//! Driven port: where the ledger chosen lives: the schema `finance` as the user of the session (standalone), or the server
//! (client).
//! `load` reads it whole; `persist` keeps, after a change was applied to the ledger in memory, what those events changed.
//! What the storage refuses (the role of the user does not write) comes back as `error.Denied`; a ledger that someone
//! else changed since it was read (the client mode) as `error.Changed`: it is read again; a session that ended on the
//! server, or whose connection to the database fell, as `error.Expired`; a server that cannot be reached
//! as `error.Unreachable`; a database this `dracma` lost its claim on, where nothing is written until it is claimed
//! again, as `error.Unclaimed`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const Id = @import("domain/shared/id.zig").Id;

/// The store as its adapter gives it: `context` is the adapter's and goes back to it in each call.
pub const LedgerStore = struct {
    context: *anyopaque,
    load_fn: *const fn (*anyopaque, Allocator, Id) anyerror!replicas.Replica,
    persist_fn: *const fn (*anyopaque, Allocator, *const replicas.Replica, []const events.Payload) anyerror!void,

    /// The ledger `id` as it is kept.
    pub fn load(self: LedgerStore, gpa: Allocator, id: Id) !replicas.Replica {
        return self.load_fn(self.context, gpa, id);
    }

    /// Keeps what `payloads` changed in `replica`, which already has them applied; all or nothing.
    pub fn persist(self: LedgerStore, scratch: Allocator, replica: *const replicas.Replica, payloads: []const events.Payload) !void {
        return self.persist_fn(self.context, scratch, replica, payloads);
    }
};
