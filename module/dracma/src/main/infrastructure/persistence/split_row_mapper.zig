//! A leg of a transaction and a row of `transaction_split`. The amount is signed in the row (positive comes in) and
//! positive in the leg, with its direction.
//!
//! The interface of `persistence/split_row_mapper/`, for the rest of `persistence/`.
const split_row_mapper = @import("infrastructure/persistence/split_row_mapper/split_row_mapper.zig");
pub const map = split_row_mapper.map;
pub const values = split_row_mapper.values;
const types = @import("infrastructure/persistence/split_row_mapper/types.zig");
pub const Cells = types.Cells;
pub const Error = types.Error;
pub const Params = types.Params;
pub const Split = types.Split;
pub const columns = types.columns;
