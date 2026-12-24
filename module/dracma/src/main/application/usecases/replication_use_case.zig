//! Use cases of the replication (events, snapshot, reduction between devices) context: in the server, a change a client
//! sends is checked against the rules of the domain (`domain/replication/validation.zig`), stamped there as events of
//! the server, after everything the ledger applied, and applied to the ledger read for the request, one payload after
//! another, as the rules write it (texts clean) and not as it was sent; the first refused stops it (the
//! ledger read for the request is then thrown away). What checking and applying a payload takes is given back before the
//! next one, so that a change of many payloads takes no more memory than its largest: the ledger copies what it keeps.
const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const ids = @import("domain/shared/id.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;

/// Applies `payloads` to `replica` as one change of `device`; null when done, else why not, its texts in `scratch`.
pub fn change(io: std.Io, scratch: Allocator, replica: *replicas.Replica, device: ids.Id, payloads: []const events.Payload) !?Refusal {
    const validation = @import("domain/replication/validation.zig");
    if (payloads.len == 0) return validation.not_a_change;
    const hlcs = @import("domain/replication/hlc.zig");
    var clock: hlcs.Clock = .{ .last = @bitCast(replica.last.hlc) };
    const now: u64 = @intCast(@max(std.Io.Clock.real.now(io).toMilliseconds(), 0));

    var arena: std.heap.ArenaAllocator = .init(scratch);
    defer arena.deinit();
    const reduce = @import("domain/replication/reduce.zig");
    for (payloads) |payload| {
        _ = arena.reset(.retain_capacity);
        const accepted = switch (try validation.check(replica, arena.allocator(), payload)) {
            .done => |value| value,
            .refused => |refused| return try refused.copied(scratch),
        };
        const header: events.Header = .{ .id = ids.random(io), .ledger = replica.ledger.id, .device = device, .hlc = try clock.tick(now) };
        _ = try reduce.receive(replica, arena.allocator(), .{ .header = header, .payload = accepted });
    }
    return null;
}
