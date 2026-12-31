//! The methods of `Transactions`, which owns the texts and legs of what it keeps.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("domain/ledger/transaction/types.zig");
const Transaction = types.Transaction;
const Transactions = types.Transactions;
const Id = @import("domain/shared.zig").id.Id;

pub fn init(gpa: Allocator) Transactions {
    return .{ .arena = .init(gpa) };
}

pub fn deinit(self: *Transactions) void {
    self.arena.deinit();
}

pub fn find(self: *const Transactions, id: Id) ?*const Transaction {
    return self.items.getPtr(id);
}

pub fn all(self: *const Transactions) []const Transaction {
    return self.items.values();
}

/// Writes a transaction, new or not; the order of the first writing stays.
pub fn put(self: *Transactions, transaction: Transaction) Allocator.Error!void {
    const arena = self.arena.allocator();
    var copy = transaction;
    copy.name = try optional(arena, transaction.name);
    copy.description = try optional(arena, transaction.description);
    copy.note = try optional(arena, transaction.note);
    const legs = try arena.dupe(types.Leg, transaction.legs);
    for (legs) |*leg| leg.memo = try optional(arena, leg.memo);
    copy.legs = legs;
    copy.written = if (self.find(transaction.id)) |stored| stored.written else given(self, transaction.written);
    try self.items.put(arena, transaction.id, copy);
    self.writes = @max(self.writes, copy.written);
}

pub fn remove(self: *Transactions, id: Id) void {
    _ = self.items.orderedRemove(id);
}

/// An order already given stays, as when restoring.
fn given(self: *const Transactions, written: u64) u64 {
    return if (written != 0) written else self.writes + 1;
}

fn optional(arena: Allocator, text: ?[]const u8) Allocator.Error!?[]const u8 {
    const value = text orelse return null;
    return try arena.dupe(u8, value);
}
