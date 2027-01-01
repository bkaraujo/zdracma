//! A table: a header, then rows in a scrolling list (only those in sight are described) with a scroll bar always in
//! sight at their right. Per row: `row`, a `cell` per column, `endRow`. A row is chosen by a click; the app keeps
//! which one. Rows of two lines are taller (`tall`, `rowOf`). For rows that are a tree, see `tree.zig`.
//!
//! The interface of `widgets/table/`, read as `widgets.table`.
const table = @import("infrastructure/ui/widgets/table/table.zig");
pub const begin = table.begin;
pub const cell = table.cell;
pub const coloredCell = table.coloredCell;
pub const end = table.end;
pub const endRow = table.endRow;
pub const row = table.row;
pub const rowOf = table.rowOf;
pub const tall = table.tall;
const types = @import("infrastructure/ui/widgets/table/types.zig");
pub const Column = types.Column;
