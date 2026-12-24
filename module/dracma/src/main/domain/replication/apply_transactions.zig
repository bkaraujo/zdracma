//! Applying the events of transactions and of the closing.
const std = @import("std");
const Allocator = std.mem.Allocator;

const closing = @import("domain/ledger/closing.zig");
const model = @import("domain/ledger/transaction.zig");
const Transaction = model.Transaction;
const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const Replica = replicas.Replica;
const ids = @import("domain/shared/id.zig");

/// Writes the transaction, or holds it: an account that is gone, or a change of what a month closed moves.
pub fn written(replica: *Replica, scratch: Allocator, header: events.Header, transaction: Transaction) Allocator.Error!void {
    if (replica.deleted.contains(transaction.id)) return;
    var moved = transaction;
    const legs = try scratch.dupe(model.Leg, transaction.legs);
    var known = true;
    for (legs) |*leg| {
        leg.account = replica.redirected(leg.account);
        if (leg.item) |item| {
            if (!replica.ledger.projects.items.contains(item)) leg.item = null;
        }
        known = known and replica.ledger.chart.find(leg.account) != null;
    }
    moved.legs = legs;
    if (!known or try rewrites(replica, scratch, moved)) return replica.held.put(moved);
    replica.held.remove(moved.id);
    try replica.stamps.put(replica.arena.allocator(), moved.id, .{ .device = header.device, .hlc = header.hlc.value() });
    try replica.ledger.transactions.put(moved);
}

/// Whether writing changes what the month closed moves.
fn rewrites(replica: *const Replica, scratch: Allocator, transaction: Transaction) Allocator.Error!bool {
    const stored = if (replica.ledger.transactions.find(transaction.id)) |found| found.* else null;
    return !try closing.sameClosed(&replica.ledger, scratch, stored, transaction);
}

pub fn deleted(replica: *Replica, id: ids.Id) Allocator.Error!void {
    try replica.remember(&replica.deleted, id);
    replica.ledger.transactions.remove(id);
    replica.held.remove(id);
}

/// Only the writing held goes: the transaction as it was written before stays.
pub fn discarded(replica: *Replica, id: ids.Id) void {
    replica.held.remove(id);
}

/// Closes, holding what was written up to the month without the closing device knowing.
pub fn closed(replica: *Replica, scratch: Allocator, spec: events.Closing) Allocator.Error!void {
    replica.ledger.close(spec.period);
    const transactions = &replica.ledger.transactions;
    var gone: std.ArrayList(ids.Id) = .empty;
    for (transactions.all()) |transaction| {
        if (wasSeen(replica, spec, transaction.id) or closing.open(&replica.ledger, transaction) == null) continue;
        try replica.held.put(transaction);
        try gone.append(scratch, transaction.id);
    }
    for (gone.items) |id| transactions.remove(id);
}

/// Whether the closing device knew the last writing; without a stamp, it is of a snapshot.
fn wasSeen(replica: *const Replica, spec: events.Closing, id: ids.Id) bool {
    const stamp = replica.stamps.get(id) orelse return true;
    for (spec.seen) |entry| {
        if (ids.eql(entry.device, stamp.device)) return entry.hlc >= stamp.hlc;
    }
    return false;
}
