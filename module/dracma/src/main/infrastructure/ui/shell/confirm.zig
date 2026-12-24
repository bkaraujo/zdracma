//! Whether a change whose fate is unknown (the answer of the store did not come) is in the ledger read again after it:
//! it is when writing it once more changes nothing. So a change that was kept is never asked to be made twice.
//! The change is applied by the rules of convergence, as who keeps the ledger does; what only tells who wrote what and
//! when (tombstones and the versions seen at a closing) is not compared, since the database does not keep it.
const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");

/// Whether `kept` already holds what `payloads` do. `scratch` is an arena.
pub fn holds(gpa: Allocator, scratch: Allocator, kept: *const replicas.Replica, payloads: []const events.Payload) !bool {
    const reduce = @import("domain/replication/reduce.zig");
    const snapshot = @import("domain/replication/snapshot.zig");
    var again = try snapshot.restore(gpa, kept.ledger.id, try snapshot.state(scratch, kept));
    defer again.deinit();
    for (payloads, 1..) |payload, at| {
        var id: [16]u8 = @splat(0);
        std.mem.writeInt(u64, id[0..8], at, .little);
        const header: events.Header = .{ .id = id, .ledger = kept.ledger.id, .device = @splat(0xff), .hlc = .{ .wall_ms = @intCast(at) } };
        _ = try reduce.receive(&again, scratch, .{ .header = header, .payload = numbered(kept, payload) });
    }
    return std.mem.eql(u8, try written(scratch, kept), try written(scratch, &again));
}

/// An account is numbered by who keeps it: the number it has there is not a difference of the change.
fn numbered(kept: *const replicas.Replica, payload: events.Payload) events.Payload {
    var out = payload;
    switch (out) {
        .account_created, .account_changed => |*account| {
            if (kept.ledger.chart.find(account.id)) |found| account.sequence = found.sequence;
        },
        else => {},
    }
    return out;
}

/// What the screens show of `replica`, in bytes, to be compared.
fn written(scratch: Allocator, replica: *const replicas.Replica) ![]const u8 {
    const codec = @import("infrastructure/persistence/codec.zig");
    const snapshot = @import("domain/replication/snapshot.zig");
    var out: std.Io.Writer.Allocating = .init(scratch);
    for (try snapshot.state(scratch, replica)) |payload| {
        const shown: events.Payload = switch (payload) {
            .account_deleted, .transaction_deleted => continue,
            .ledger_closed => |closing| .{ .ledger_closed = .{ .period = closing.period } },
            else => payload,
        };
        try codec.encode(&out.writer, .{ .header = std.mem.zeroes(events.Header), .payload = shown });
    }
    return out.written();
}
