//! Use cases of the replication (events, snapshot, reduction between devices) context: in the server, a change a client
//! sends is checked against the rules of the domain (`domain/replication/validation.zig`), stamped there as events of
//! the server, after everything the ledger applied, and applied to the ledger read for the request, one payload after
//! another, as the rules write it (texts clean) and not as it was sent; the first refused stops it (the
//! ledger read for the request is then thrown away).
const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const ids = @import("domain/shared/id.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;

/// Applies `payloads` to `replica` as one change of `device`; null when done, else why not (nothing applied).
pub fn change(io: std.Io, scratch: Allocator, replica: *replicas.Replica, device: ids.Id, payloads: []const events.Payload) !?Refusal {
    const validation = @import("domain/replication/validation.zig");
    if (payloads.len == 0) return validation.not_a_change;
    const hlcs = @import("domain/replication/hlc.zig");
    var clock: hlcs.Clock = .{ .last = @bitCast(replica.last.hlc) };
    const now: u64 = @intCast(@max(std.Io.Clock.real.now(io).toMilliseconds(), 0));

    const reduce = @import("domain/replication/reduce.zig");
    for (payloads) |payload| {
        const accepted = switch (try validation.check(replica, scratch, payload)) {
            .done => |value| value,
            .refused => |refused| return refused,
        };
        const header: events.Header = .{ .id = ids.random(io), .ledger = replica.ledger.id, .device = device, .hlc = try clock.tick(now) };
        _ = try reduce.receive(replica, scratch, .{ .header = header, .payload = accepted });
    }
    return null;
}
