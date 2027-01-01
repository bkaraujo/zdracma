//! The types of `persistence/split_row_mapper`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const persistence = @import("commons/persistence.zig");
const model = @import("domain/ledger.zig").transaction;
const ids = @import("domain/shared.zig").id;
const tables = @import("infrastructure/persistence/transaction_table.zig").Split;

/// A row: the leg, the transaction it is of and its place there.
pub const Split = struct { transaction: ids.Id, position: u16, leg: model.Leg };

/// The columns of a row, in the order `map` reads the cells and `values` gives the parameters.
pub const columns = [_][]const u8{
    tables.id,
    tables.transaction,
    tables.account,
    tables.position,
    tables.amount,
    tables.installment,
    tables.due,
    tables.realized,
    tables.reversal,
    tables.memo,
    tables.item,
    tables.created,
    tables.updated,
};

/// A row read, one cell for each of `columns`.
pub const Cells = [columns.len]persistence.Cell;
/// A row to write, one parameter for each of `columns`.
pub const Params = [columns.len]persistence.Param;

/// `BadRow`: a cell that is missing or that does not read as its column.
pub const Error = error{BadRow} || Allocator.Error;
