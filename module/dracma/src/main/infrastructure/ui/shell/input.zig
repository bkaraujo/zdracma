//! The platform's events in the UI's terms: the main button only, key presses only (a release does nothing in the UI),
//! the scroll in whole pixels. What the UI has no use for is null.
//!
//! The interface of `shell/input/`, for the rest of `shell/`.
const input = @import("infrastructure/ui/shell/input/input.zig");
pub const convert = input.convert;
const types = @import("infrastructure/ui/shell/input/types.zig");
pub const Carry = types.Carry;
