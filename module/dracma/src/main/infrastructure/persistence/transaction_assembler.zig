//! Rows of `transaction` and of `transaction_split` → the transactions of the ledger, each with its legs in their places.
//! The transaction is realized when every leg is (the Java reads the mark of each leg).
const std = @import("std");
const Allocator = std.mem.Allocator;

const model = @import("domain/ledger.zig").transaction;
const store = @import("domain/ledger.zig").transaction;
const Split = @import("infrastructure/persistence/split_row_mapper.zig").Split;

/// Puts the transactions into `into`, in the order of `headers`; `splits` come ordered by transaction and position. A leg
/// of a transaction that is not among `headers` is a bad row.
pub fn assemble(scratch: Allocator, into: *store.Transactions, headers: []const model.Transaction, splits: []const Split) !void {
    const ids = @import("domain/shared.zig").id;
    var places: std.AutoHashMapUnmanaged(ids.Id, usize) = .empty;
    for (headers, 0..) |header, place| try places.put(scratch, header.id, place);
    const legs = try scratch.alloc(std.ArrayList(model.Leg), headers.len);
    @memset(legs, .empty);
    for (splits) |split| {
        const place = places.get(split.transaction) orelse return error.BadRow;
        try legs[place].append(scratch, split.leg);
    }
    for (headers, legs) |header, found| {
        var transaction = header;
        transaction.legs = found.items;
        transaction.realized = true;
        for (transaction.legs) |leg| transaction.realized = transaction.realized and leg.realized != false;
        try into.put(transaction);
    }
}

/// The rows of the legs of `transaction`, in their places; the rules refuse one with more legs than there are places.
pub fn splitsOf(scratch: Allocator, transaction: model.Transaction) (Allocator.Error || error{TooManyLegs})![]const Split {
    const result = try scratch.alloc(Split, transaction.legs.len);
    for (result, transaction.legs, 0..) |*split, leg, position| {
        const place = std.math.cast(u16, position + 1) orelse return error.TooManyLegs;
        split.* = .{ .transaction = transaction.id, .position = place, .leg = leg };
    }
    return result;
}
