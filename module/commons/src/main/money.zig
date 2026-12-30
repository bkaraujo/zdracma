//! Money in cents: a value of its own, with its arithmetic, the share in parts, the reading of typed text and the writing.
//!
//! The public API of `money`: the files of `money/` are private.
const types = @import("money/types.zig");
pub const Money = types.Money;
