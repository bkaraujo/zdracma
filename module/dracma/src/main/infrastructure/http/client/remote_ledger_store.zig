//! The store of the ledger chosen in the client mode: the routes of the ledger on the server
//! (`infrastructure/http/server/ledger_routes.zig`). `load` reads the ledger whole and keeps its version; `persist`
//! sends what one change did, made on that version. A ledger that someone else changed since (409) is `error.Changed`,
//! a role that does not write (403) `error.Denied`: the book reads the ledger again and says why. A session that ended
//! (401) is `error.Expired`: the window goes back to Entrar. A server without its claim on the database (423) is
//! `error.Unclaimed`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const stores = @import("application/ports/ledger_store.zig");
const events = @import("domain/replication.zig").event;
const replicas = @import("domain/replication.zig").replica;
const Id = @import("domain/shared.zig").id.Id;
const remotes = @import("infrastructure/http/client/remote.zig");
const wire = @import("infrastructure/http/wire/ledger_wire.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.http.client";

/// What reading or keeping a ledger may fail with; `refusedAs` tells which one each status of the server is.
pub const Error = remotes.Error || error{ Changed, Denied, Expired, Refused, Unclaimed, NoLedger, Invalid };

/// Owns only `versions`: the ledgers it loads are of who asks for them.
pub const RemoteLedgerStore = struct {
    remote: *remotes.Remote,
    /// The version of each ledger as it was last read or kept.
    versions: std.AutoHashMapUnmanaged(Id, u64) = .empty,
    /// The store of the changes, when this one reads over another connection: its versions are the ones kept.
    of: ?*RemoteLedgerStore = null,
    /// Held while `versions` is read or written: the two connections are on different threads.
    guard: std.atomic.Mutex = .unlocked,
    /// What the screens show, which a change asks of the server with it; none, the screens ask after.
    views: ?*@import("infrastructure/http/client/screen_views.zig").ScreenViews = null,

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
        const snapshot = @import("domain/replication.zig").snapshot;
        var replica = try snapshot.restore(gpa, id, payloads);
        errdefer replica.deinit();
        try self.note(id, state.version);
        return replica;
    }

    /// Where the versions are.
    fn versioned(self: *RemoteLedgerStore) *RemoteLedgerStore {
        return self.of orelse self;
    }

    fn note(self: *RemoteLedgerStore, id: Id, version: u64) Allocator.Error!void {
        const source = self.versioned();
        source.hold();
        defer source.guard.unlock();
        try source.versions.put(source.remote.gpa, id, version);
    }

    fn versionOf(self: *RemoteLedgerStore, id: Id) u64 {
        const source = self.versioned();
        source.hold();
        defer source.guard.unlock();
        return source.versions.get(id) orelse 0;
    }

    fn hold(self: *RemoteLedgerStore) void {
        // Held only for one entry of the map.
        while (!self.guard.tryLock()) std.atomic.spinLoopHint();
    }

    /// Sends what `payloads` did to the ledger of `replica`, made on the version last read; the version the server
    /// answers is the one from now on.
    pub fn persist(self: *RemoteLedgerStore, scratch: Allocator, replica: *const replicas.Replica, payloads: []const events.Payload) Error!void {
        const id = replica.ledger.id;
        const sent = try scratch.alloc(wire.Payload, payloads.len);
        for (sent, payloads) |*slot, payload| slot.* = try wire.payloadOf(scratch, payload);
        const version = self.versionOf(id);
        const path = try remotes.route(scratch, "/ledgers/{s}/changes", id);
        if (self.views) |views| self.remote.views = try views.names(scratch, id);
        defer self.remote.views = "";
        const kept = switch (try self.remote.call(wire.Kept, scratch, .post, path, wire.Change{ .version = version, .payloads = sent })) {
            .done => |kept| kept,
            .refused => |refused| return refusedAs(refused.status.code(), refused.refusal.key),
        };
        try self.note(id, kept.version);
        // Kept already: what does not fit in memory here is asked of the server.
        if (self.views) |views| views.give(id, kept.views) catch {};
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
