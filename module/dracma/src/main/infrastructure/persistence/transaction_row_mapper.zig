//! A `Transaction` without its legs and a row of `transaction`. The legs are the rows of `split_row_mapper.zig`.
//!
//! The interface of `persistence/transaction_row_mapper/`, for the rest of `persistence/`.
const transaction_row_mapper = @import("infrastructure/persistence/transaction_row_mapper/transaction_row_mapper.zig");
pub const map = transaction_row_mapper.map;
pub const values = transaction_row_mapper.values;
const types = @import("infrastructure/persistence/transaction_row_mapper/types.zig");
pub const Cells = types.Cells;
pub const Error = types.Error;
pub const Params = types.Params;
pub const columns = types.columns;
