//! A one-line text field over an `Editor`: click or drag to place the caret and select, arrows, Home/End (Shift
//! extends), Backspace/Delete, all but Home/End by word with Control, Control+A/C/X/V with the system's clipboard, Enter
//! submits. The text scrolls sideways to keep the caret in sight.
//!
//! The interface of `widgets/field/`, read as `widgets.field`.
const field_of = @import("infrastructure/ui/widgets/field/field.zig");
pub const field = field_of.field;
const types = @import("infrastructure/ui/widgets/field/types.zig");
pub const Options = types.Options;
pub const Result = types.Result;
