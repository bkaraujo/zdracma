//! Driven port: a ledger shared by the clients of the server, with its version. `load` reads it whole and says its
//! version; `keep` keeps what a change did to it, only while the ledger is still at the version the change was made on,
//! and answers the next one. A change made on an older version is `error.Conflict`: someone kept another first.
const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const Id = @import("domain/shared/id.zig").Id;

/// The ledger and the version it was read at.
pub const Loaded = struct { replica: replicas.Replica, version: u64 };

pub const SharedLedger = struct {
    context: *anyopaque,
    load_fn: *const fn (*anyopaque, Allocator, Id) anyerror!Loaded,
    keep_fn: *const fn (*anyopaque, Allocator, *const replicas.Replica, []const events.Payload, u64) anyerror!u64,

    pub fn load(self: SharedLedger, gpa: Allocator, id: Id) !Loaded {
        return self.load_fn(self.context, gpa, id);
    }

    /// Keeps what `payloads` changed in `replica`, which already has them applied, made on `version`; the version now.
    pub fn keep(self: SharedLedger, scratch: Allocator, replica: *const replicas.Replica, payloads: []const events.Payload, version: u64) !u64 {
        return self.keep_fn(self.context, scratch, replica, payloads, version);
    }
};
