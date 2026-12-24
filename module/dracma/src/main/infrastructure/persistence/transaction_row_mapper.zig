//! A `Transaction` without its legs and a row of `transaction`: the `Mapping` of the generic repository
//! (`commons/persistence/repository/repository.zig`). The legs are the rows of `split_row_mapper.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const executors = @import("commons/persistence/repository/executor.zig");
const sqls = @import("commons/persistence/repository/sql.zig");
const Transaction = @import("domain/ledger/transaction.zig").Transaction;
const ids = @import("domain/shared/id.zig");
const texts = @import("infrastructure/persistence/cell_text.zig");
const tables = @import("infrastructure/persistence/transaction_table.zig");

pub const columns = [_][]const u8{
    tables.id,
    tables.installments,
    tables.posted,
    tables.label,
    tables.description,
    tables.note,
    tables.created,
    tables.updated,
};

/// An update keeps when it was born.
pub const table: sqls.Table = .{
    .name = tables.name,
    .columns = &columns,
    .primary_keys = &.{tables.id},
    .immutable = &.{tables.created},
};

pub const Cells = [columns.len]executors.Cell;
pub const Params = [columns.len]executors.Param;

pub const Error = error{BadRow} || Allocator.Error;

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

fn required(cell: executors.Cell) error{BadRow}![]const u8 {
    return cell orelse error.BadRow;
}

fn optional(arena: Allocator, cell: executors.Cell) Allocator.Error!?[]const u8 {
    const text = cell orelse return null;
    return try arena.dupe(u8, text);
}
