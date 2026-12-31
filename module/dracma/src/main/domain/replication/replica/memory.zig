//! What a device remembers of the events.
const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("domain/replication/event.zig");
const types = @import("domain/replication/replica/types.zig");
const Replica = types.Replica;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

pub fn init(gpa: Allocator, ledger: Id, roots: [5]Id) Allocator.Error!Replica {
    return .{ .ledger = try .init(gpa, ledger, roots), .arena = .init(gpa), .held = .init(gpa) };
}

pub fn deinit(self: *Replica) void {
    self.ledger.deinit();
    self.held.deinit();
    self.arena.deinit();
}

/// Records that the event of `header` was applied.
pub fn record(self: *Replica, header: events.Header) Allocator.Error!void {
    const arena = self.arena.allocator();
    try self.applied.put(arena, header.id, {});
    const slot = try self.seen.getOrPut(arena, header.device);
    slot.value_ptr.* = if (slot.found_existing) @max(slot.value_ptr.*, header.hlc.value()) else header.hlc.value();
    const key: events.Key = .of(header);
    if (key.order(self.last) == .gt) self.last = key;
}

pub fn remember(self: *Replica, set: *std.array_hash_map.Auto(Id, void), id: Id) Allocator.Error!void {
    try set.put(self.arena.allocator(), id, {});
}

/// The account that stands for `account`, following the redirects of deletions.
pub fn redirected(self: *const Replica, account: Id) Id {
    var current = account;
    var steps: usize = 0;
    while (self.redirects.get(current)) |into| : (steps += 1) {
        if (steps > self.redirects.count()) break;
        current = into;
    }
    return current;
}

/// What the device knows, for a closing to carry.
pub fn versions(self: *const Replica, scratch: Allocator) Allocator.Error![]const events.Seen {
    const result = try scratch.alloc(events.Seen, self.seen.count());
    for (result, self.seen.keys(), self.seen.values()) |*entry, device, hlc| entry.* = .{ .device = device, .hlc = hlc };
    return result;
}
