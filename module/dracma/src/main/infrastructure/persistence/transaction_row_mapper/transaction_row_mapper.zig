//! The functions of `persistence/transaction_row_mapper`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const persistence = @import("commons/persistence.zig");
const Transaction = @import("domain/ledger.zig").transaction.Transaction;
const ids = @import("domain/shared.zig").id;
const texts = @import("infrastructure/persistence/cell_text.zig");
const types = @import("infrastructure/persistence/transaction_row_mapper/types.zig");
const Cells = types.Cells;
const Error = types.Error;
const Params = types.Params;

/// The texts are copied into `arena`; the legs are none, and the mark of realized is the one of the legs.
pub fn map(arena: Allocator, cells: Cells) Error!Transaction {
    return .{
        .id = ids.parse(try required(cells[0])) orelse return error.BadRow,
        .installments = try texts.whole(u16, try required(cells[1])),
        .date = try texts.keptDay(try required(cells[2])),
        .name = try optional(arena, cells[3]),
        .description = try optional(arena, cells[4]),
        .note = try optional(arena, cells[5]),
        .legs = &.{},
    };
}

/// Every column as text; the times are the server's `now`.
pub fn values(arena: Allocator, transaction: Transaction) Allocator.Error!Params {
    var buffer: [36]u8 = undefined;
    return .{
        try arena.dupe(u8, ids.text(transaction.id, &buffer)),
        try std.fmt.allocPrint(arena, "{d}", .{transaction.installments}),
        try texts.dayText(arena, transaction.date),
        transaction.name,
        transaction.description,
        transaction.note,
        "now",
        "now",
    };
}

fn required(cell: persistence.Cell) error{BadRow}![]const u8 {
    return cell orelse error.BadRow;
}

fn optional(arena: Allocator, cell: persistence.Cell) Allocator.Error!?[]const u8 {
    const text = cell orelse return null;
    return try arena.dupe(u8, text);
}
