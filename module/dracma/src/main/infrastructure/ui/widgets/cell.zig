//! A figure edited in its own cell, as in a spreadsheet. It takes the keyboard when it opens, with the figure marked: the
//! first digit typed replaces it, and from then on it types like the money field (digits enter on the right). Enter,
//! Tab and the arrows confirm and say where to go; Control+Enter confirms for the cells after it; Escape gives up; a
//! click anywhere else confirms where it is.
//!
//! The interface of `widgets/cell/`, read as `widgets.cell`.
const cell = @import("infrastructure/ui/widgets/cell/cell.zig");
pub const editor = cell.editor;
const types = @import("infrastructure/ui/widgets/cell/types.zig");
pub const Editing = types.Editing;
pub const Move = types.Move;
