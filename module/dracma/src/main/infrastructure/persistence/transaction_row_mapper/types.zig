//! The types of `persistence/transaction_row_mapper`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const persistence = @import("commons/persistence.zig");
const tables = @import("infrastructure/persistence/transaction_table.zig");

/// The columns of a row, in the order `map` reads the cells and `values` gives the parameters.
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

/// A row read, one cell for each of `columns`.
pub const Cells = [columns.len]persistence.Cell;
/// A row to write, one parameter for each of `columns`.
pub const Params = [columns.len]persistence.Param;

/// `BadRow`: a cell that is missing or that does not read as its column.
pub const Error = error{BadRow} || Allocator.Error;
