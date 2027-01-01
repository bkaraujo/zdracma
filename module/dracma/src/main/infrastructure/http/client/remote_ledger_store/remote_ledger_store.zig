//! The functions of `client/remote_ledger_store`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const stores = @import("application/ledger.zig");
const events = @import("domain/replication.zig").event;
const replicas = @import("domain/replication.zig").replica;
const Id = @import("domain/shared.zig").id.Id;
const remotes = @import("infrastructure/http/client/remote.zig");
const types = @import("infrastructure/http/client/remote_ledger_store/types.zig");
const Error = types.Error;
const RemoteLedgerStore = types.RemoteLedgerStore;
const wire = @import("infrastructure/http/wire.zig").ledger;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.http.client.remote_ledger_store";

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
    try note(self, id, state.version);
    return replica;
}

/// Where the versions are.
fn versioned(self: *RemoteLedgerStore) *RemoteLedgerStore {
    return self.of orelse self;
}

fn note(self: *RemoteLedgerStore, id: Id, version: u64) Allocator.Error!void {
    const source = versioned(self);
    source.hold();
    defer source.guard.unlock();
    try source.versions.put(source.remote.gpa, id, version);
}

fn versionOf(self: *RemoteLedgerStore, id: Id) u64 {
    const source = versioned(self);
    source.hold();
    defer source.guard.unlock();
    return source.versions.get(id) orelse 0;
}

pub fn hold(self: *RemoteLedgerStore) void {
    // Held only for one entry of the map.
    while (!self.guard.tryLock()) std.atomic.spinLoopHint();
}

/// Sends what `payloads` did to the ledger of `replica`, made on the version last read; the version the server
/// answers is the one from now on.
pub fn persist(self: *RemoteLedgerStore, scratch: Allocator, replica: *const replicas.Replica, payloads: []const events.Payload) Error!void {
    const id = replica.ledger.id;
    const sent = try scratch.alloc(wire.Payload, payloads.len);
    for (sent, payloads) |*slot, payload| slot.* = try wire.payloadOf(scratch, payload);
    const version = versionOf(self, id);
    const path = try remotes.route(scratch, "/ledgers/{s}/changes", id);
    if (self.views) |views| self.remote.views = try views.names(scratch, id);
    defer self.remote.views = "";
    const kept = switch (try self.remote.call(wire.Kept, scratch, .post, path, wire.Change{ .version = version, .payloads = sent })) {
        .done => |kept| kept,
        .refused => |refused| return refusedAs(refused.status.code(), refused.refusal.key),
    };
    try note(self, id, kept.version);
    // Kept already: what does not fit in memory here is asked of the server.
    if (self.views) |views| views.give(id, kept.views) catch {};
}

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
