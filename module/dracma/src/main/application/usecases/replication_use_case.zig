//! Use cases of the replication (events, snapshot, reduction between devices) context: in the server, a change a client
//! sends is stamped there, as events of the server, after everything the ledger applied, and applied to the ledger read
//! for the request. What a change carries that only a snapshot or a new ledger has is refused.
const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const ids = @import("domain/shared/id.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;

/// Applies `payloads` to `replica` as one change of `device`; null when done, else why not (nothing applied).
pub fn change(io: std.Io, scratch: Allocator, replica: *replicas.Replica, device: ids.Id, payloads: []const events.Payload) !?Refusal {
    if (payloads.len == 0) return Refusal.validation("ledger.change.invalid");
    for (payloads) |payload| {
        switch (payload) {
            .ledger_created, .transaction_held => return Refusal.validation("ledger.change.invalid"),
            else => {},
        }
    }
    const hlcs = @import("domain/replication/hlc.zig");
    var clock: hlcs.Clock = .{ .last = @bitCast(replica.last.hlc) };
    const now: u64 = @intCast(@max(std.Io.Clock.real.now(io).toMilliseconds(), 0));

    const reduce = @import("domain/replication/reduce.zig");
    for (payloads) |payload| {
        const header: events.Header = .{ .id = ids.random(io), .ledger = replica.ledger.id, .device = device, .hlc = try clock.tick(now) };
        _ = try reduce.receive(replica, scratch, .{ .header = header, .payload = payload });
    }
    return null;
}
