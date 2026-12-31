//! The transactions of a ledger, by id and in the order of writing. It owns their texts and legs.
const std = @import("std");
const Allocator = std.mem.Allocator;

const model = @import("domain/ledger/transaction.zig");
const Transaction = model.Transaction;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// The transactions of a ledger. What `find` and `all` answer is valid until the next `put` or `remove`.
pub const Transactions = struct {
    /// What is replaced stays until `deinit`.
    arena: std.heap.ArenaAllocator,
    items: std.array_hash_map.Auto(Id, Transaction) = .empty,
    /// The greatest order given to a transaction (`Transaction.written`).
    writes: u64 = 0,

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
        const legs = try arena.dupe(model.Leg, transaction.legs);
        for (legs) |*leg| leg.memo = try optional(arena, leg.memo);
        copy.legs = legs;
        copy.written = if (self.find(transaction.id)) |stored| stored.written else self.given(transaction.written);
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
};
