//! The store of the ledger chosen in the client mode: the routes of the ledger on the server
//! (`infrastructure/http/server/ledger_routes.zig`). `load` reads the ledger whole and keeps its version; `persist`
//! sends what one change did, made on that version. A ledger that someone else changed since (409) is `error.Changed`,
//! a role that does not write (403) `error.Denied`: the book reads the ledger again and says why. A session that ended
//! (401) is `error.Expired`: the window goes back to Entrar. A server without its claim on the database (423) is
//! `error.Unclaimed`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const stores = @import("application/ports/ledger_store.zig");
const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const Id = @import("domain/shared/id.zig").Id;
const remotes = @import("infrastructure/http/client/remote.zig");
const wire = @import("infrastructure/http/wire/ledger_wire.zig");

const module_name: []const u8 = "dracma.infrastructure.http.client";

pub const Error = remotes.Error || error{ Changed, Denied, Expired, Refused, Unclaimed, NoLedger, Invalid };

pub const RemoteLedgerStore = struct {
    remote: *remotes.Remote,
    /// The version of each ledger as it was last read or kept.
    versions: std.AutoHashMapUnmanaged(Id, u64) = .empty,

    pub fn deinit(self: *RemoteLedgerStore) void {
        self.versions.deinit(self.remote.gpa);
    }

    /// Valid while `self` is.
    pub fn store(self: *RemoteLedgerStore) stores.LedgerStore {
        return .{ .context = self, .load_fn = loadOf, .persist_fn = persistOf };
    }

    fn loadOf(context: *anyopaque, gpa: Allocator, id: Id) anyerror!replicas.Replica {
        const self: *RemoteLedgerStore = @ptrCast(@alignCast(context));
        return self.load(gpa, id);
    }

    fn persistOf(context: *anyopaque, scratch: Allocator, replica: *const replicas.Replica, payloads: []const events.Payload) anyerror!void {
        const self: *RemoteLedgerStore = @ptrCast(@alignCast(context));
        return self.persist(scratch, replica, payloads);
    }

    /// The ledger `id` as the server keeps it; its version from now on is the one read.
    pub fn load(self: *RemoteLedgerStore, gpa: Allocator, id: Id) Error!replicas.Replica {
        var arena = std.heap.ArenaAllocator.init(self.remote.gpa);
        defer arena.deinit();
        const scratch = arena.allocator();
        const path = try remotes.route(scratch, "/ledgers/{s}/state", id);
        const state = switch (try self.remote.call(wire.State, scratch, .get, path, null)) {
            .done => |state| state,
            .refused => |refused| return refusedAs(refused.status.code(), refused.refusal.key),
        };
        const payloads = try scratch.alloc(events.Payload, state.payloads.len);
        for (payloads, state.payloads) |*slot, payload| slot.* = try wire.payloadFrom(scratch, payload);
        const snapshot = @import("domain/replication/snapshot.zig");
        var replica = try snapshot.restore(gpa, id, payloads);
        errdefer replica.deinit();
        try self.versions.put(self.remote.gpa, id, state.version);
        return replica;
    }

    /// Sends what `payloads` did to the ledger of `replica`, made on the version last read; the version the server
    /// answers is the one from now on.
    pub fn persist(self: *RemoteLedgerStore, scratch: Allocator, replica: *const replicas.Replica, payloads: []const events.Payload) Error!void {
        const id = replica.ledger.id;
        const sent = try scratch.alloc(wire.Payload, payloads.len);
        for (sent, payloads) |*slot, payload| slot.* = try wire.payloadOf(scratch, payload);
        const version = self.versions.get(id) orelse 0;
        const path = try remotes.route(scratch, "/ledgers/{s}/changes", id);
        const kept = switch (try self.remote.call(wire.Kept, scratch, .post, path, wire.Change{ .version = version, .payloads = sent })) {
            .done => |kept| kept,
            .refused => |refused| return refusedAs(refused.status.code(), refused.refusal.key),
        };
        try self.versions.put(self.remote.gpa, id, kept.version);
    }
};

/// What a refusal of the server means for the book.
fn refusedAs(code: u16, key: []const u8) Error {
    const logger = @import("commons/logger.zig");
    logger.info(module_name, "ledger refused ({d}): {s}", .{ code, key });
    return switch (code) {
        401 => error.Expired,
        409 => error.Changed,
        403 => error.Denied,
        423 => error.Unclaimed,
        else => error.Refused,
    };
}
