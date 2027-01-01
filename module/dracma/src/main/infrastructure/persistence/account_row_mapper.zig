//! An `Account` of the chart and a row of `account`. The cells come by position, in the order of `columns`.
//!
//! The interface of `persistence/account_row_mapper/`, for the rest of `persistence/`.
const account_row_mapper = @import("infrastructure/persistence/account_row_mapper/account_row_mapper.zig");
pub const map = account_row_mapper.map;
pub const values = account_row_mapper.values;
const types = @import("infrastructure/persistence/account_row_mapper/types.zig");
pub const Cells = types.Cells;
pub const Error = types.Error;
pub const Params = types.Params;
pub const columns = types.columns;
