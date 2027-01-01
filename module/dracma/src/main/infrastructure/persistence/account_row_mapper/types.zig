//! The types of `persistence/account_row_mapper`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const persistence = @import("commons/persistence.zig");
const account_table = @import("infrastructure/persistence/account_table.zig");

/// The columns read and written, in the order of the cells and of the parameters: `map` and `values` go by position.
pub const columns = [_][]const u8{
    account_table.id,
    account_table.ledger,
    account_table.sequence,
    account_table.parent,
    account_table.label,
    account_table.kind,
    account_table.opening_equity,
    account_table.closing_day,
    account_table.due_day,
    account_table.created,
    account_table.updated,
    account_table.inactive,
};

/// A row read, a cell for each of `columns`.
pub const Cells = [columns.len]persistence.Cell;
/// The parameters of a row to write, one for each of `columns`.
pub const Params = [columns.len]persistence.Param;

/// What stops a row from being read: a cell missing or not of its type, or no memory.
pub const Error = error{BadRow} || Allocator.Error;
