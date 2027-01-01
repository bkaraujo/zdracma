//! The functions of `ledger/shared`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("application/ledger/shared/types.zig");
const Loaded = types.Loaded;
const Part = types.Part;
const SharedLedger = types.SharedLedger;
const events = @import("domain/replication.zig").event;
const replicas = @import("domain/replication.zig").replica;
const Id = @import("domain/shared.zig").id.Id;

pub fn load(self: SharedLedger, gpa: Allocator, id: Id) !Loaded {
    return self.load_fn(self.context, gpa, id);
}

/// The chart, the month closed and what `part` says, and nothing else.
pub fn loadPart(self: SharedLedger, gpa: Allocator, id: Id, part: Part) !Loaded {
    return self.part_fn(self.context, gpa, id, part);
}

/// Keeps what `payloads` changed in `replica`, which already has them applied, made on `version`; the version now.
pub fn keep(self: SharedLedger, scratch: Allocator, replica: *const replicas.Replica, payloads: []const events.Payload, version: u64) !u64 {
    return self.keep_fn(self.context, scratch, replica, payloads, version);
}
